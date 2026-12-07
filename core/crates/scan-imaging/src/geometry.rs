use crate::{ImagingError, Quad, Result, RgbImage};
use image::imageops;
use rayon::prelude::*;

/// Controls the dimensions of a rectified page.
#[derive(Debug, Clone, Default)]
pub struct WarpOptions {
    /// Caps the estimated long edge, preserving aspect ratio.
    pub max_long_edge: Option<u32>,
    /// Exact output dimensions; takes precedence over the cap.
    pub output_size: Option<(u32, u32)>,
}

/// Estimates the flattened dimensions by averaging opposite edge lengths.
pub fn estimate_output_size(quad: &Quad) -> (u32, u32) {
    let [a, b, c, d] = quad.points();
    (
        (0.5 * (a.distance(&b) + d.distance(&c))).round().max(1.0) as u32,
        (0.5 * (a.distance(&d) + b.distance(&c))).round().max(1.0) as u32,
    )
}

pub(crate) fn fit((w, h): (u32, u32), cap: u32) -> (u32, u32) {
    let long = w.max(h);
    if long <= cap {
        return (w, h);
    }
    if cap == 0 || w == 0 || h == 0 {
        return (0, 0);
    }
    let scale =
        |n| ((u64::from(n) * u64::from(cap) + u64::from(long / 2)) / u64::from(long)).max(1) as u32;
    (scale(w), scale(h))
}

/// Inverse-maps the unit rectangle into a convex source quad with bilinear sampling.
/// Samples beyond the image use the nearest border. A single output row or column samples its midline.
pub fn warp_perspective(image: &RgbImage, quad: &Quad, options: &WarpOptions) -> Result<RgbImage> {
    warp_perspective_with_aspect(image, quad, options, None)
}

/// Locks width/height in corner order. Without a lock, uses a centred, square-pixel
/// pinhole camera estimate when the two vanishing directions constrain the focal length.
pub fn warp_perspective_with_aspect(
    image: &RgbImage,
    quad: &Quad,
    options: &WarpOptions,
    aspect: Option<f64>,
) -> Result<RgbImage> {
    if aspect.is_some_and(|r| !r.is_finite() || r <= 0.0) {
        return Err(ImagingError::InvalidInput(
            "invalid paper aspect ratio".into(),
        ));
    }
    let (sw, sh) = image.dimensions();
    let points = quad.points();
    if sw == 0
        || sh == 0
        || !points.iter().all(|p| p.x.is_finite() && p.y.is_finite())
        || !quad.is_convex()
    {
        return Err(ImagingError::InvalidInput(
            "expected a nonempty image and a finite convex quad".into(),
        ));
    }
    let [(ax, ay), (bx, by), (cx, cy), (dx, dy)] = points.map(|p| (f64::from(p.x), f64::from(p.y)));
    // With a strictly convex quad the projective denominator has one sign throughout the rectangle.
    let det = (bx - cx) * (dy - cy) - (dx - cx) * (by - cy);
    let sx = ax - bx + cx - dx;
    let sy = ay - by + cy - dy;
    let g = (sx * (dy - cy) - (dx - cx) * sy) / det;
    let h = ((bx - cx) * sy - sx * (by - cy)) / det;
    if ![1.0 + g, 1.0 + h, 1.0 + g + h]
        .iter()
        .all(|v| v.is_finite() && *v > 0.0)
    {
        return Err(ImagingError::InvalidInput(
            "singular perspective transform".into(),
        ));
    }
    let (w, height) = options.output_size.unwrap_or_else(|| {
        let edges = estimate_output_size(quad);
        let long = edges
            .0
            .max(edges.1)
            .min(options.max_long_edge.unwrap_or(u32::MAX));
        let ratio = aspect.or_else(|| {
            // The columns of the homography map the page's orthogonal unit axes.
            // After subtracting the principal point, their dot product gives f².
            if g.abs().min(h.abs()) < 0.01 {
                return None;
            }
            let cx = f64::from(sw) * 0.5;
            let cy = f64::from(sh) * 0.5;
            let u = (bx - ax + g * (bx - cx), by - ay + g * (by - cy));
            let v = (dx - ax + h * (dx - cx), dy - ay + h * (dy - cy));
            let f2 = -(u.0 * v.0 + u.1 * v.1) / (g * h);
            let side2 = f64::from(sw.max(sh)).powi(2);
            // Near-parallel edges and off-centre crops may imply an implausible camera.
            if !(0.05 * side2..=25.0 * side2).contains(&f2) {
                return None;
            }
            let r = ((u.0 * u.0 + u.1 * u.1 + f2 * g * g) / (v.0 * v.0 + v.1 * v.1 + f2 * h * h))
                .sqrt();
            (r.is_finite() && r > 0.0).then_some(r)
        });
        match ratio {
            Some(r) if r >= 1.0 => (long, (f64::from(long) / r).round().max(1.0) as u32),
            Some(r) => ((f64::from(long) * r).round().max(1.0) as u32, long),
            None => fit(edges, long),
        }
    });
    if w == 0 || height == 0 || u64::from(w) * u64::from(height) > (512 << 20) / 3 {
        return Err(ImagingError::InvalidInput(
            "invalid or excessive output dimensions".into(),
        ));
    }

    let stride = sw as usize * 3;
    let src = image.as_raw();
    let mut out = RgbImage::new(w, height);
    let step = 1.0 / f64::from(w.saturating_sub(1).max(1));
    let start = if w == 1 { 0.5 } else { 0.0 };
    let ux = bx - ax + g * bx;
    let uy = by - ay + g * by;
    out.par_chunks_mut(w as usize * 3)
        .enumerate()
        .for_each(|(y, row)| {
            let v = if height == 1 {
                0.5
            } else {
                y as f64 / f64::from(height - 1)
            };
            let x0 = ax + v * (dx - ax + h * dx) + start * ux;
            let y0 = ay + v * (dy - ay + h * dy) + start * uy;
            let z0 = 1.0 + v * h + start * g;
            for (x, pixel) in row.chunks_exact_mut(3).enumerate() {
                let u = x as f64 * step;
                let inv_z = 1.0 / (z0 + u * g);
                let xx = ((x0 + u * ux) * inv_z).clamp(0.0, f64::from(sw - 1));
                let yy = ((y0 + u * uy) * inv_z).clamp(0.0, f64::from(sh - 1));
                let ix = xx as usize;
                let iy = yy as usize;
                let left = ix * 3;
                let right = (ix + 1).min(sw as usize - 1) * 3;
                let top = iy * stride;
                let bottom = (iy + 1).min(sh as usize - 1) * stride;
                let fx = (xx - ix as f64) as f32;
                let fy = (yy - iy as f64) as f32;
                for (c, out) in pixel.iter_mut().enumerate() {
                    let a = src[top + left + c] as f32;
                    let b = src[bottom + left + c] as f32;
                    let t = a + fx * (src[top + right + c] as f32 - a);
                    let s = b + fx * (src[bottom + right + c] as f32 - b);
                    *out = (t + fy * (s - t) + 0.5) as u8;
                }
            }
        });
    Ok(out)
}

/// Clockwise quarter turns for an upright page.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Rotation {
    /// Preserve orientation.
    #[default]
    Deg0,
    /// One clockwise quarter turn.
    Deg90,
    /// A half turn.
    Deg180,
    /// Three clockwise quarter turns.
    Deg270,
}

/// Returns an image rotated clockwise in increments of 90 degrees.
pub fn rotate(image: &RgbImage, rotation: Rotation) -> RgbImage {
    match rotation {
        Rotation::Deg0 => image.clone(),
        Rotation::Deg90 => imageops::rotate90(image),
        Rotation::Deg180 => imageops::rotate180(image),
        Rotation::Deg270 => imageops::rotate270(image),
    }
}

/// Downscales to the long-edge limit. A zero limit yields an empty image.
pub fn resize_to_fit(image: &RgbImage, max_long_edge: u32) -> RgbImage {
    let (w, h) = fit(image.dimensions(), max_long_edge);
    if (w, h) == image.dimensions() {
        image.clone()
    } else if w == 0 || h == 0 {
        RgbImage::new(w, h)
    } else {
        imageops::resize(image, w, h, imageops::FilterType::Triangle)
    }
}
