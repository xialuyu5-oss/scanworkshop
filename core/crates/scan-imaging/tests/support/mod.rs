use image::Rgb;
use scan_imaging::{Point, Quad, RgbImage};

pub struct Rng(pub u32);
impl Rng {
    fn next(&mut self) -> u32 {
        self.0 = self.0.wrapping_mul(1664525).wrapping_add(1013904223);
        self.0
    }
    fn unit(&mut self) -> f32 {
        (self.next() >> 8) as f32 / 16777216.0
    }
    fn signed(&mut self) -> f32 {
        2.0 * self.unit() - 1.0
    }
}

// Independent of the production warp: solve eight image-to-page constraints by
// pivoted elimination. The renderer samples page coordinates in the camera frame.
fn image_to_page(quad: Quad) -> [f64; 8] {
    let mut system = [[0.0; 9]; 8];
    for (i, (p, (u, v))) in quad
        .points()
        .into_iter()
        .zip([(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)])
        .enumerate()
    {
        let (x, y) = (f64::from(p.x), f64::from(p.y));
        system[2 * i] = [x, y, 1.0, 0.0, 0.0, 0.0, -u * x, -u * y, u];
        system[2 * i + 1] = [0.0, 0.0, 0.0, x, y, 1.0, -v * x, -v * y, v];
    }
    for i in 0..8 {
        let pivot = (i..8)
            .max_by(|&a, &b| system[a][i].abs().total_cmp(&system[b][i].abs()))
            .unwrap();
        system.swap(i, pivot);
        let divisor = system[i][i];
        for v in &mut system[i] {
            *v /= divisor;
        }
        let row = system[i];
        for (j, other) in system.iter_mut().enumerate() {
            if i == j {
                continue;
            }
            let c = other[i];
            for (v, r) in other.iter_mut().zip(row) {
                *v -= c * r;
            }
        }
    }
    system.map(|row| row[8])
}

pub fn page() -> RgbImage {
    RgbImage::from_fn(320, 240, |x, y| {
        if (24..93).contains(&x) && (24..44).contains(&y) {
            Rgb([185, 65, 51])
        } else if (63..208).contains(&y)
            && y % 13 < 2
            && x > 22
            && x < 285 - (y / 13) % 5 * 13
            && (x + y / 13) % 31 > 3
        {
            Rgb([37, 40, 45])
        } else {
            Rgb([241, 239, 232])
        }
    })
}

pub fn scene(seed: u32, w: u32, h: u32, lighting: bool) -> (RgbImage, Quad) {
    let mode = seed % 6;
    let mut rng = Rng(seed.wrapping_mul(2654435761).wrapping_add(17));
    let (wf, hf) = (w as f32, h as f32);
    let angle = if mode == 0 {
        0.0
    } else if mode == 1 {
        35.0 * rng.signed().signum()
    } else {
        rng.signed() * 28.0
    };
    let (sin, cos) = angle.to_radians().sin_cos();
    let wide = if mode == 0 {
        0.965
    } else {
        0.61 + rng.unit() * 0.13
    };
    let high = if mode == 0 {
        0.96
    } else {
        0.54 + rng.unit() * 0.12
    };
    let shrink = (0.94 * wf / (wf * wide * cos.abs() + hf * high * sin.abs()))
        .min(0.94 * hf / (wf * wide * sin.abs() + hf * high * cos.abs()))
        .min(1.0);
    let shift = if mode == 0 { 0.0 } else { 0.014 };
    let cx = wf * (0.5 + shift * rng.signed());
    let cy = hf * (0.5 + shift * rng.signed());
    let jitter = if mode == 0 { 0.004 } else { 0.025 };
    let corners = [(-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)].map(|(x, y)| {
        let (xx, yy) = (x * wf * wide * shrink, y * hf * high * shrink);
        Point::new(
            cx + xx * cos - yy * sin + jitter * wf * rng.signed(),
            cy + xx * sin + yy * cos + jitter * hf * rng.signed(),
        )
    });
    let quad = Quad::from_unordered(corners);
    let m = image_to_page(quad);
    let paper = page();
    let scene = RgbImage::from_fn(w, h, |x, y| {
        let (xx, yy) = (f64::from(x), f64::from(y));
        let z = 1.0 + m[6] * xx + m[7] * yy;
        let (u, v) = (
            ((xx * m[0] + yy * m[1] + m[2]) / z) as f32,
            ((xx * m[3] + yy * m[4] + m[5]) / z) as f32,
        );
        let noise = rng.signed();
        let occluded = mode == 5 && lighting && (0.28..0.49).contains(&u) && v < 0.06;
        let values = if (0.0..=1.0).contains(&u) && (0.0..=1.0).contains(&v) && !occluded {
            let p = paper.get_pixel((u * 319.0).round() as u32, (v * 239.0).round() as u32);
            let shade = if lighting {
                (0.84 + 0.15 * u)
                    * if mode == 2 && v > 0.38 + 0.22 * u {
                        0.64
                    } else {
                        1.0
                    }
            } else {
                1.0
            };
            p.0.map(|v| v as f32 * shade + if lighting { noise * 3.0 } else { 0.0 })
        } else {
            let busy = mode == 3;
            let wood = mode == 4;
            let grain = if busy {
                ((x / 11 + y / 19) % 2) as f32 * 32.0 + 22.0 * (yy * 0.08 + xx * 0.025).sin() as f32
            } else {
                4.0 * (yy * 0.22 + xx * 0.012).sin() as f32
            };
            let base = if wood {
                [191.0, 170.0, 134.0]
            } else {
                [79.0, 66.0, 56.0]
            };
            base.map(|v| v + grain + noise * if busy { 26.0 } else { 9.0 })
        };
        Rgb(values.map(|n| n.round() as u8))
    });
    (scene, quad)
}
