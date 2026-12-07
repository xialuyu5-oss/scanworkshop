use crate::RgbImage;
use rayon::prelude::*;

/// Appearance preset applied before manual tonal adjustments.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Filter {
    /// Untouched colour.
    Original,
    /// Removes uneven lighting, whitens paper and slightly boosts colour.
    #[default]
    Enhance,
    /// Gently lifts shadows while retaining the paper tone.
    Lighten,
    /// Shadow-corrected greyscale.
    Grayscale,
    /// Adaptively thresholded, pure black and white.
    BlackWhite,
}

/// Finishing adjustments for a page, applied at its existing resolution.
#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct EnhanceOptions {
    /// Base appearance preset.
    pub filter: Filter,
    /// Brightness shift from -1 to 1, with 0 neutral.
    pub brightness: f32,
    /// Contrast change from -1 to 1, with 0 neutral.
    pub contrast: f32,
    /// Unsharp-mask strength from 0 to 1.
    pub sharpen: f32,
}

fn luma([r, g, b]: [u8; 3]) -> u8 {
    ((54 * u32::from(r) + 183 * u32::from(g) + 19 * u32::from(b) + 128) >> 8) as u8
}

struct Paper {
    cols: usize,
    rows: usize,
    levels: Vec<f32>,
}

// A high local percentile ignores ink. Grayscale closing on this coarse grid
// bridges solid headers without smearing individual glyphs into the illumination field.
impl Paper {
    fn estimate(image: &RgbImage) -> Self {
        let (w, h) = image.dimensions();
        let tile = (w.min(h) / 24).clamp(12, 96);
        let (cols, rows) = (w.div_ceil(tile) as usize, h.div_ceil(tile) as usize);
        let mut levels = Vec::with_capacity(cols * rows);
        for y in 0..rows {
            let y0 = (y as u64 * u64::from(h) / rows as u64) as u32;
            let y1 = ((y + 1) as u64 * u64::from(h) / rows as u64) as u32;
            for x in 0..cols {
                let x0 = (x as u64 * u64::from(w) / cols as u64) as u32;
                let x1 = ((x + 1) as u64 * u64::from(w) / cols as u64) as u32;
                let mut hist = [0u16; 256];
                let mut total = 0usize;
                for yy in (y0..y1).step_by(((y1 - y0) / 16).max(1) as usize) {
                    for xx in (x0..x1).step_by(((x1 - x0) / 16).max(1) as usize) {
                        let p = image.get_pixel(xx, yy).0;
                        let hi = *p.iter().max().unwrap_or(&0);
                        let lo = *p.iter().min().unwrap_or(&0);
                        // Saturated ink is a poor illuminant sample.
                        if hi - lo < 45 {
                            hist[luma(p) as usize] += 1;
                            total += 1;
                        }
                    }
                }
                let mut remaining = total * 4 / 5;
                let level = hist
                    .iter()
                    .position(|&n| {
                        if remaining < usize::from(n) {
                            true
                        } else {
                            remaining -= usize::from(n);
                            false
                        }
                    })
                    .map_or(-1.0, |value| value as f32);
                levels.push(level);
            }
        }
        // Tiles inside a colour photo may contain no neutral pixels at all.
        // Extend the closest measured illuminant across the photo. In the
        // absence of any neutral reference, keep the original exposure.
        if levels.contains(&-1.0) {
            let mut queue: std::collections::VecDeque<_> =
                (0..levels.len()).filter(|&i| levels[i] >= 0.0).collect();
            if queue.is_empty() {
                levels.fill(255.0);
            }
            while let Some(i) = queue.pop_front() {
                let x = i % cols;
                let y = i / cols;
                for (nx, ny) in [
                    (x.saturating_sub(1), y),
                    ((x + 1).min(cols - 1), y),
                    (x, y.saturating_sub(1)),
                    (x, (y + 1).min(rows - 1)),
                ] {
                    let j = ny * cols + nx;
                    if levels[j] < 0.0 {
                        levels[j] = levels[i];
                        queue.push_back(j);
                    }
                }
            }
        }
        let extreme = |input: &[f32], dilate: bool| {
            let mut out = Vec::with_capacity(input.len());
            for y in 0..rows {
                for x in 0..cols {
                    let mut value = if dilate { 0.0f32 } else { 255.0 };
                    for yy in y.saturating_sub(2)..=(y + 2).min(rows - 1) {
                        for xx in x.saturating_sub(2)..=(x + 2).min(cols - 1) {
                            let v = input[yy * cols + xx];
                            value = if dilate { value.max(v) } else { value.min(v) };
                        }
                    }
                    out.push(value);
                }
            }
            out
        };
        let closed = extreme(&extreme(&levels, true), false);
        // A large ink block may occupy entire tiles. Bound its estimated paper
        // level with brighter paper on BOTH sides along either axis. A one-sided
        // lighting gradient then stays intact, even at the darkest edge.
        // A header touching the frame may have visible paper on just one side.
        let mut sorted = levels.clone();
        let idx = sorted.len() * 9 / 10;
        let white = *sorted.select_nth_unstable_by(idx, f32::total_cmp).1;
        let mut floor = vec![(white * 0.45).max(48.0); levels.len()];
        let mut bridge = |start: usize, step: usize, len: usize| {
            let mut left = Vec::with_capacity(len);
            let mut high = 0.0f32;
            for j in 0..len {
                high = high.max(levels[start + j * step]);
                left.push(high);
            }
            high = 0.0;
            for j in (0..len).rev() {
                let i = start + j * step;
                high = high.max(levels[i]);
                floor[i] = floor[i].max(0.82 * high.min(left[j]));
            }
        };
        for y in 0..rows {
            bridge(y * cols, 1, cols);
        }
        for x in 0..cols {
            bridge(x, cols, rows);
        }
        for ((v, closed), floor) in levels.iter_mut().zip(closed).zip(floor) {
            // Use closing to fill substantial depressions. On a smooth ramp the
            // original estimates also remain valid at the two borders.
            if closed - *v > 32.0 {
                *v = closed;
            }
            *v = v.max(floor);
        }
        Self { cols, rows, levels }
    }
}

fn grid_pos(i: usize, n: usize, length: usize) -> (usize, usize, f32) {
    let pos = ((i as f32 + 0.5) * n as f32 / length as f32 - 0.5).clamp(0.0, (n - 1) as f32);
    let lo = pos as usize;
    (lo, (lo + 1).min(n - 1), pos - lo as f32)
}

fn setting(value: f32, min: f32, max: f32) -> f32 {
    if value.is_finite() {
        value.clamp(min, max)
    } else {
        0.0
    }
}

/// Applies the selected filter, brightness, contrast and unsharp mask in that order.
pub fn enhance(image: &RgbImage, options: &EnhanceOptions) -> RgbImage {
    let (w, h) = (image.width() as usize, image.height() as usize);
    if w == 0 || h == 0 {
        return image.clone();
    }
    let filter = options.filter;
    let brightness = setting(options.brightness, -1.0, 1.0) * 255.0;
    let contrast = setting(options.contrast, -1.0, 1.0);
    let gain = if contrast >= 0.0 {
        1.0 + 3.0 * contrast
    } else {
        1.0 + contrast
    };
    let bias = (brightness - 127.5) * gain + 127.5;
    let strength = setting(options.sharpen, 0.0, 1.0);
    let tone = |v: f32| (v * gain + bias + 0.5) as u8;

    let mut out = image.clone();
    let visible = &mut out.as_mut()[..w * h * 3];
    if filter == Filter::Original {
        if brightness != 0.0 || contrast != 0.0 {
            let lut = std::array::from_fn::<_, 256, _>(|i| tone(i as f32));
            visible.par_chunks_mut(8192).for_each(|chunk| {
                for v in chunk {
                    *v = lut[*v as usize]
                }
            });
        }
    } else {
        let paper = Paper::estimate(image);
        let xs: Vec<_> = (0..w).map(|x| grid_pos(x, paper.cols, w)).collect();
        visible
            .par_chunks_mut(w * 3)
            .enumerate()
            .for_each(|(y, row)| {
                let (a, b, fy) = grid_pos(y, paper.rows, h);
                let bg: Vec<_> = (0..paper.cols)
                    .map(|x| {
                        let top = paper.levels[a * paper.cols + x];
                        top + fy * (paper.levels[b * paper.cols + x] - top)
                    })
                    .collect();
                for (p, &(l, r, fx)) in row.chunks_exact_mut(3).zip(&xs) {
                    let level = bg[l] + fx * (bg[r] - bg[l]);
                    let lum = luma([p[0], p[1], p[2]]) as f32;
                    match filter {
                        Filter::BlackWhite => {
                            let v = if lum < level * 0.85 { 0.0 } else { 255.0 };
                            p.fill(if tone(v) >= 128 { 255 } else { 0 });
                        }
                        Filter::Grayscale => p.fill(tone(lum * 255.0 / level)),
                        Filter::Lighten => {
                            let scale = 1.0 + 0.45 * (255.0 / level - 1.0);
                            for v in p {
                                *v = tone(f32::from(*v) * scale);
                            }
                        }
                        Filter::Enhance => {
                            // Limit gain by the brightest channel before increasing saturation:
                            // a bright red stamp retains its hue even on strongly shaded paper.
                            let hi = p[0].max(p[1]).max(p[2]) as f32;
                            let scale = 255.0 / level.max(hi);
                            for v in p {
                                *v = tone((hi + (f32::from(*v) - hi) * 1.06) * scale);
                            }
                        }
                        Filter::Original => unreachable!(),
                    }
                }
            });
    }
    if strength > 0.0 && filter != Filter::BlackWhite && w >= 3 && h >= 3 {
        let src = out.clone();
        let stride = w * 3;
        out.as_mut()[..w * h * 3]
            .par_chunks_mut(stride)
            .enumerate()
            .for_each(|(y, row)| {
                if y == 0 || y + 1 == h {
                    return;
                }
                for (x, v) in row.iter_mut().enumerate().take(stride - 3).skip(3) {
                    let i = y * stride + x;
                    let blur = (f32::from(src.as_raw()[i - 3])
                        + f32::from(src.as_raw()[i + 3])
                        + f32::from(src.as_raw()[i - stride])
                        + f32::from(src.as_raw()[i + stride]))
                        * 0.25;
                    let base = f32::from(*v);
                    *v = (base + strength * (base - blur) + 0.5) as u8;
                }
            });
    }
    out
}
