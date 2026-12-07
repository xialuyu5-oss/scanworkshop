use rten::Model;
use rten_tensor::{Layout, NdTensor};

use crate::{OcrError, Point, Quad, Result, RgbImage};

const HEIGHT: usize = 48;
const BASE_WIDTH: usize = 320;

pub(crate) fn recognize(
    model: &Model,
    image: &RgbImage,
    quad: Quad,
    dictionary: &[String],
) -> Result<(String, f32)> {
    let input = line_tensor(image, quad)?;
    let output = model
        .run_one(input.into(), None)
        .map_err(|err| OcrError::Inference(format!("recognizer: {err}")))?;
    let scores: NdTensor<f32, 3> = output.try_into().map_err(|err| {
        OcrError::Inference(format!(
            "recognizer output must be a rank-3 float tensor: {err}"
        ))
    })?;
    let [batch, steps, classes] = scores.shape();
    if batch != 1 || steps == 0 || classes != dictionary.len() + 1 {
        return Err(OcrError::Inference(format!(
            "unexpected recognizer output shape {:?}, expected [1, time, {}]",
            scores.shape(),
            dictionary.len() + 1,
        )));
    }
    decode_ctc(&scores.into_data(), dictionary)
}

fn line_tensor(image: &RgbImage, quad: Quad) -> Result<NdTensor<f32, 4>> {
    let width = quad.tl.distance(&quad.tr).max(quad.bl.distance(&quad.br));
    let height = quad.tl.distance(&quad.bl).max(quad.tr.distance(&quad.br));

    // A counter-clockwise quarter turn maps the original right edge to the top.
    let ([tl, tr, br, bl], width, height) = if height >= 1.5 * width {
        ([quad.tr, quad.br, quad.bl, quad.tl], height, width)
    } else {
        (quad.points(), width, height)
    };
    let content_width = (width / height * HEIGHT as f32).ceil() as usize;
    // Width 320 is the model's nominal size. Leave extra columns at normalized zero.
    let stride = content_width
        .max(BASE_WIDTH)
        .checked_next_multiple_of(8)
        .ok_or_else(|| OcrError::InvalidInput("text line is too wide".into()))?;
    let count = stride
        .checked_mul(3 * HEIGHT)
        .ok_or_else(|| OcrError::InvalidInput("text line is too wide".into()))?;
    let mut data = Vec::new();
    data.try_reserve_exact(count)
        .map_err(|err| OcrError::InvalidInput(format!("text line is too wide: {err}")))?;
    data.resize(count, 0.0);

    // Solve the unit-square-to-quad homography for the two projective terms.
    let (dx1, dy1) = (tr.x - br.x, tr.y - br.y);
    let (dx2, dy2) = (bl.x - br.x, bl.y - br.y);
    let (dx3, dy3) = (tl.x - tr.x + br.x - bl.x, tl.y - tr.y + br.y - bl.y);
    let determinant = dx1 * dy2 - dx2 * dy1;
    if determinant == 0.0 {
        return Err(OcrError::Inference(
            "detector returned a degenerate text quad".into(),
        ));
    }
    let g = (dx3 * dy2 - dx2 * dy3) / determinant;
    let h = (dx1 * dy3 - dx3 * dy1) / determinant;
    let ax = tr.x * (1.0 + g) - tl.x;
    let bx = bl.x * (1.0 + h) - tl.x;
    let ay = tr.y * (1.0 + g) - tl.y;
    let by = bl.y * (1.0 + h) - tl.y;
    for y in 0..HEIGHT {
        let v = y as f32 / (HEIGHT - 1) as f32;
        for x in 0..content_width {
            let u = x as f32 / content_width.saturating_sub(1).max(1) as f32;
            let scale = 1.0 / (g * u + h * v + 1.0);
            let point = Point::new(
                (ax * u + bx * v + tl.x) * scale,
                (ay * u + by * v + tl.y) * scale,
            );
            let rgb = bilinear(image, point);
            for channel in 0..3 {
                data[(channel * HEIGHT + y) * stride + x] = rgb[2 - channel] / 127.5 - 1.0;
            }
        }
    }
    Ok(NdTensor::from_data([1, 3, HEIGHT, stride], data))
}

fn bilinear(image: &RgbImage, point: Point) -> [f32; 3] {
    let x = point.x.clamp(0.0, (image.width() - 1) as f32);
    let y = point.y.clamp(0.0, (image.height() - 1) as f32);
    let (x0, y0) = (
        (x as u32).min(image.width() - 1),
        (y as u32).min(image.height() - 1),
    );
    let (x1, y1) = (
        (x0 + 1).min(image.width() - 1),
        (y0 + 1).min(image.height() - 1),
    );
    let (fx, fy) = (x - x0 as f32, y - y0 as f32);
    let tl = image.get_pixel(x0, y0);
    let tr = image.get_pixel(x1, y0);
    let bl = image.get_pixel(x0, y1);
    let br = image.get_pixel(x1, y1);
    std::array::from_fn(|channel| {
        let top = f32::from(tl[channel]) * (1.0 - fx) + f32::from(tr[channel]) * fx;
        let bottom = f32::from(bl[channel]) * (1.0 - fx) + f32::from(br[channel]) * fx;
        top * (1.0 - fy) + bottom * fy
    })
}

fn decode_ctc(scores: &[f32], dictionary: &[String]) -> Result<(String, f32)> {
    let mut text = String::new();
    let mut confidence = 0.0;
    let mut kept = 0;
    let mut previous = 0;
    for row in scores.chunks_exact(dictionary.len() + 1) {
        let mut best = 0;
        for index in 1..row.len() {
            if row[index] > row[best] {
                best = index;
            }
        }
        let probability = row[best];
        if !(0.0..=1.0).contains(&probability) {
            return Err(OcrError::Inference(
                "recognizer did not return valid probabilities".into(),
            ));
        }
        if best != 0 && best != previous {
            text.push_str(&dictionary[best - 1]);
            confidence += probability;
            kept += 1;
        }
        previous = best;
    }
    if kept != 0 {
        confidence /= kept as f32;
    }
    Ok((text, confidence))
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::Rgb;

    #[test]
    fn ctc_collapses_repeats_before_removing_blanks() {
        let dictionary = ["中".into(), "A".into(), " ".into()];
        let scores = [
            [0.0, 0.8, 0.2, 0.0],
            [0.0, 0.9, 0.1, 0.0],
            [1.0, 0.0, 0.0, 0.0],
            [0.4, 0.6, 0.0, 0.0],
            [0.0, 0.0, 0.1, 0.9],
            [0.2, 0.0, 0.8, 0.0],
            [1.0, 0.0, 0.0, 0.0],
        ];
        let (text, confidence) = decode_ctc(scores.as_flattened(), &dictionary).unwrap();
        assert_eq!(text, "中中 A");
        assert!((confidence - 0.775).abs() < 1e-6);
        assert_eq!(
            decode_ctc(&[1.0, 0.0, 0.0, 0.0], &dictionary).unwrap(),
            (String::new(), 0.0)
        );
    }

    #[test]
    fn tall_crop_rotates_into_a_horizontal_bgr_tensor() {
        let mut image = RgbImage::new(5, 13);
        image.put_pixel(4, 0, Rgb([0, 128, 255]));
        let quad = Quad::full(4, 12);
        let tensor = line_tensor(&image, quad).unwrap();
        assert_eq!(tensor.shape(), [1, 3, 48, 320]);
        assert_eq!(tensor[[0, 0, 0, 0]], 1.0);
        assert_eq!(tensor[[0, 2, 0, 0]], -1.0);
        assert_eq!(tensor[[0, 0, 0, 144]], 0.0);
    }
}
