use image::imageops::{self, FilterType};
use rten::Model;
use rten_imageproc::{
    find_contours, min_area_rect, BoundingRect, PointF, RetrievalMode, RotatedRect, IMAGENET_MEAN,
    IMAGENET_STD_DEV,
};
use rten_tensor::{AsView, Layout, NdTensor};

use crate::{OcrError, OcrOptions, Point, Quad, Result, RgbImage};

pub(crate) fn detect(model: &Model, image: &RgbImage, options: &OcrOptions) -> Result<Vec<Quad>> {
    let (width, height) = detection_size(image.width(), image.height(), options.det_long_edge);
    let shape = [1, 3, height as usize, width as usize];
    let count = shape
        .iter()
        .try_fold(1usize, |count, &dim| count.checked_mul(dim))
        .ok_or_else(|| OcrError::InvalidInput("detector input is too large".into()))?;
    let mut data = Vec::new();
    data.try_reserve_exact(count)
        .map_err(|err| OcrError::InvalidInput(format!("detector input is too large: {err}")))?;
    let resized = imageops::resize(image, width, height, FilterType::Triangle);
    for channel in 0..3 {
        let (mean, std) = (IMAGENET_MEAN[channel], IMAGENET_STD_DEV[channel]);
        // The model's DecodeImage stage is configured for BGR.
        data.extend(
            resized
                .pixels()
                .map(|pixel| (f32::from(pixel[2 - channel]) / 255.0 - mean) / std),
        );
    }
    let input = NdTensor::from_data(shape, data);
    let output = model
        .run_one(input.into(), None)
        .map_err(|err| OcrError::Inference(format!("detector: {err}")))?;
    let map: NdTensor<f32, 4> = output.try_into().map_err(|err| {
        OcrError::Inference(format!(
            "detector output must be a rank-4 float tensor: {err}"
        ))
    })?;
    let [batch, channels, rows, cols] = map.shape();
    if batch != 1
        || channels != 1
        || rows == 0
        || cols == 0
        || rows > (i32::MAX - 2) as usize
        || cols > (i32::MAX - 2) as usize
    {
        return Err(OcrError::Inference(format!(
            "unexpected detector output shape {:?}",
            map.shape()
        )));
    }
    let mask = NdTensor::from_data(
        [rows, cols],
        map.iter()
            .map(|&score| score > options.det_threshold)
            .collect::<Vec<_>>(),
    );
    let contours = find_contours(mask.view(), RetrievalMode::External);
    let scale_x = image.width() as f32 / cols as f32;
    let scale_y = image.height() as f32 / rows as f32;
    let mut boxes = Vec::new();
    for contour in contours.iter() {
        let points: Vec<_> = contour.iter().map(|p| p.to_f32()).collect();
        let Some(rect) = min_area_rect(&points) else {
            continue;
        };
        let rect = enclose_contour(rect, &points);
        if rect.width().min(rect.height()) < 3.0 {
            continue;
        }
        let bounds = rect.bounding_rect().integral_bounding_rect();
        let mut sum = 0.0;
        let mut pixels = 0usize;
        for y in bounds.top().max(0)..=bounds.bottom().min(rows as i32 - 1) {
            for x in bounds.left().max(0)..=bounds.right().min(cols as i32 - 1) {
                if rect.contains(PointF::from_yx(y as f32, x as f32)) {
                    sum += map[[0, 0, y as usize, x as usize]];
                    pixels += 1;
                }
            }
        }
        if pixels == 0 || !(options.box_threshold..=1.0).contains(&(sum / pixels as f32)) {
            continue;
        }
        let expanded = unclip(rect, options.unclip_ratio);
        if !expanded.width().is_finite() || !expanded.height().is_finite() {
            return Err(OcrError::InvalidInput(
                "unclip_ratio expands a box beyond the coordinate range".into(),
            ));
        }
        let quad = Quad::from_unordered(expanded.corners().map(|p| {
            Point::new(
                (p.x * scale_x).clamp(0.0, (image.width() - 1) as f32),
                (p.y * scale_y).clamp(0.0, (image.height() - 1) as f32),
            )
        }));
        if quad.is_convex() {
            boxes.push(quad);
        }
    }
    crate::reading_order::sort_quads_reading_order(&mut boxes);
    Ok(boxes)
}

fn enclose_contour(rect: RotatedRect, points: &[PointF]) -> RotatedRect {
    // A hull-based fit can exclude points on long, shallow contours. Keep its
    // orientation and recover the extents from the contour itself when needed.
    let tolerance = rect.expanded(0.5, 0.5);
    if points.iter().all(|&p| tolerance.contains(p)) {
        return rect;
    }
    let up = rect.up_axis();
    let across = up.perpendicular();
    let mut xmin = f32::INFINITY;
    let mut xmax = f32::NEG_INFINITY;
    let mut ymin = f32::INFINITY;
    let mut ymax = f32::NEG_INFINITY;
    for point in points {
        let point = point.to_vec();
        let x = point.dot(across);
        let y = point.dot(up);
        xmin = xmin.min(x);
        xmax = xmax.max(x);
        ymin = ymin.min(y);
        ymax = ymax.max(y);
    }
    let center = across * (0.5 * (xmin + xmax)) + up * (0.5 * (ymin + ymax));
    RotatedRect::new(
        PointF::from_yx(center.y, center.x),
        up,
        xmax - xmin,
        ymax - ymin,
    )
}

fn detection_size(width: u32, height: u32, edge: u32) -> (u32, u32) {
    let long = width.max(height);
    let round = |side| {
        let units = (f64::from(side) / f64::from(long) * f64::from(edge / 32)).round();
        (units as u32).max(1) * 32
    };
    (round(width), round(height))
}

fn unclip(rect: RotatedRect, ratio: f32) -> RotatedRect {
    // Offsetting every edge of a rectangle by d adds 2d to each extent.
    // The minimum-area box around a rounded offset has the same extents.
    let distance = rect.area() / (2.0 * (rect.width() + rect.height())) * ratio;
    rect.expanded(2.0 * distance, 2.0 * distance)
}

#[cfg(test)]
mod tests {
    use super::*;
    use rten_imageproc::Vec2;

    #[test]
    fn detector_size_rounds_only_short_side_and_stays_nonzero() {
        assert_eq!(detection_size(1440, 2036, 960), (672, 960));
        assert_eq!(detection_size(100, 1, 64), (64, 32));
    }

    #[test]
    fn unclip_offsets_edges_by_area_over_perimeter() {
        let center = PointF::from_yx(10.0, 20.0);
        let rect = RotatedRect::new(center, Vec2::from_xy(1.0, 1.0), 40.0, 10.0);
        let expanded = unclip(rect, 1.5);
        assert_eq!(expanded.center(), center);
        assert_eq!(expanded.up_axis(), rect.up_axis());
        assert_eq!((expanded.width(), expanded.height()), (52.0, 22.0));
        assert_eq!(unclip(rect, 0.0).corners(), rect.corners());
    }

    #[test]
    fn repairs_a_collapsed_text_box_in_its_original_axes() {
        let center = PointF::from_yx(150.0, 350.0);
        let up = Vec2::from_xy(0.03, 1.0);
        let line = RotatedRect::new(center, up, 500.0, 10.0);
        let fit = RotatedRect::new(center, up, 500.0, 1.0);

        let rect = enclose_contour(fit, &line.corners());

        assert!((rect.width() - 500.0).abs() < 0.001);
        assert!((rect.height() - 10.0).abs() < 0.001);
        assert!(rect.up_axis().dot(fit.up_axis()) > 0.99999);
    }

    #[test]
    fn reading_order_groups_slightly_misaligned_boxes_on_one_row() {
        let at = |x, y| {
            Quad::from_unordered(
                Quad::full(30, 12)
                    .points()
                    .map(|p| Point::new(p.x + x, p.y + y)),
            )
        };
        let (a, b, c, d) = (
            at(10.0, 11.0),
            at(90.0, 8.0),
            at(12.0, 29.0),
            at(95.0, 27.0),
        );
        let mut boxes = [d, b, c, a];
        crate::reading_order::sort_quads_reading_order(&mut boxes);
        assert_eq!(boxes, [a, b, c, d]);
    }
}
