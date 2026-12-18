use crate::{Point, Quad, RgbImage};
use std::f32::consts::PI;

/// Resolution and minimum area used by the page detector.
#[derive(Debug, Clone)]
pub struct DetectOptions {
    /// Long edge of the working image, in pixels. Default 512.
    pub working_long_edge: u32,
    /// Minimum fraction of frame area covered by a page. Default 0.10.
    pub min_area_ratio: f32,
}

impl Default for DetectOptions {
    fn default() -> Self {
        Self {
            working_long_edge: 512,
            min_area_ratio: 0.10,
        }
    }
}

/// Detected outline and confidence in its four sides.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Detection {
    /// Ordered corners in the original image's pixel coordinates.
    pub quad: Quad,
    /// Edge support and contrast, capped by the weakest straight fit (0..=1).
    pub confidence: f32,
}

/// Finds paper against a contrasting surface in an RGB image.
pub fn detect_document(image: &RgbImage, options: &DetectOptions) -> Option<Detection> {
    detect(image.width(), image.height(), options, |x, y| {
        let [r, g, b] = image.get_pixel(x, y).0.map(u32::from);
        // The minimum channel also separates neutral paper from wood of similar luma.
        ((r * 54 + g * 183 + b * 19 + 128 * r.min(g).min(b)) / 384) as u8
    })
}

/// Finds a page directly on a camera luma plane. Only visible bytes of the final row are required.
pub fn detect_document_luma(
    luma: &[u8],
    width: u32,
    height: u32,
    row_stride: u32,
    options: &DetectOptions,
) -> Option<Detection> {
    if row_stride < width
        || height == 0
        || u64::from(height - 1) * u64::from(row_stride) + u64::from(width) > luma.len() as u64
    {
        return None;
    }
    detect(width, height, options, |x, y| {
        luma[y as usize * row_stride as usize + x as usize]
    })
}

#[derive(Clone, Copy)]
struct Line {
    nx: f32,
    ny: f32,
    rho: f32,
}

impl Line {
    fn alignment(self, other: Self) -> f32 {
        (self.nx * other.nx + self.ny * other.ny).abs()
    }

    fn outside(self, panel: Quad) -> bool {
        let distances = panel
            .points()
            .map(|p| p.x * self.nx + p.y * self.ny - self.rho);
        distances.iter().all(|&d| d > EDGE_HALF_SPAN)
            || distances.iter().all(|&d| d < -EDGE_HALF_SPAN)
    }

    fn intersect(self, other: Self) -> Point {
        let det = self.nx * other.ny - self.ny * other.nx;
        Point::new(
            (self.rho * other.ny - self.ny * other.rho) / det,
            (self.nx * other.rho - self.rho * other.nx) / det,
        )
    }
}

struct Plane {
    w: usize,
    h: usize,
    data: Vec<u8>,
}

// Allow for the displacement at the ends of a line voted into 2° / 2 px bins.
const EDGE_HALF_SPAN: f32 = 4.5;
// Saturate sustained paper-to-desk contrast before stronger ink or shadows
// can dominate the ranking. Bright paper on a light surface can differ by <22.
const EDGE_CONTRAST: f32 = 16.0;
const SIDE_PROBES: usize = 48;

impl Plane {
    fn sampled(
        w: usize,
        h: usize,
        sx: f32,
        sy: f32,
        pixel: &impl Fn(u32, u32) -> u8,
        width: u32,
        height: u32,
    ) -> Self {
        let samples = |i: usize, scale: f32, limit: u32| {
            [0.25, 0.75].map(|f| (((i as f32 + f) * scale) as u32).min(limit - 1))
        };
        let xs: Vec<_> = (0..w).map(|x| samples(x, sx, width)).collect();
        let mut data = Vec::with_capacity(w * h);
        for y in 0..h {
            let [a, b] = samples(y, sy, height);
            for &[l, r] in &xs {
                let sum: u16 = [pixel(l, a), pixel(r, a), pixel(l, b), pixel(r, b)]
                    .into_iter()
                    .map(u16::from)
                    .sum();
                data.push((sum / 4) as u8);
            }
        }
        // A small separable binomial blur suppresses desk texture before gradient voting.
        let mut tmp = data.clone();
        for y in 0..h {
            for x in 1..w - 1 {
                let i = y * w + x;
                tmp[i] = ((data[i - 1] as u16 + 2 * data[i] as u16 + data[i + 1] as u16) / 4) as u8;
            }
        }
        for y in 1..h - 1 {
            for x in 0..w {
                let i = y * w + x;
                data[i] = ((tmp[i - w] as u16 + 2 * tmp[i] as u16 + tmp[i + w] as u16) / 4) as u8;
            }
        }
        Self { w, h, data }
    }

    fn at(&self, x: f32, y: f32) -> f32 {
        let ix = (x.round() as usize).min(self.w - 1);
        let iy = (y.round() as usize).min(self.h - 1);
        self.data[iy * self.w + ix] as f32
    }

    fn outline(&self, min_area: f32) -> Option<Detection> {
        const ANGLES: usize = 90;
        let normals: Vec<_> = (0..ANGLES)
            .map(|i| (i as f32 * PI / ANGLES as f32).sin_cos())
            .collect();
        let radius = (self.w as f32).hypot(self.h as f32).ceil() as usize;
        let bins = radius + 3; // Signed rho, two pixels per bin.
        let mut votes = vec![0u32; ANGLES * bins];
        for y in 1..self.h - 1 {
            for x in 1..self.w - 1 {
                let i = y * self.w + x;
                let gx = self.data[i + 1] as i32 - self.data[i - 1] as i32;
                let gy = self.data[i + self.w] as i32 - self.data[i - self.w] as i32;
                let magnitude = gx.abs() + gy.abs();
                // A pale page can have a much weaker gradient than its illustrations.
                if magnitude < 6 {
                    continue;
                }
                let angle = ((gy as f32).atan2(gx as f32) * ANGLES as f32 / PI).round() as i32;
                for off in -4..=4 {
                    let a = (angle + off).rem_euclid(ANGLES as i32) as usize;
                    let (ny, nx) = normals[a];
                    let rho = x as f32 * nx + y as f32 * ny;
                    let bin = ((rho + radius as f32) * 0.5).round() as usize;
                    votes[a * bins + bin] += magnitude.min(64) as u32;
                }
            }
        }
        let floor = (self.w.min(self.h) as u32 * 3).max(90);
        let mut peaks = Vec::new();
        for (a, row) in votes.chunks_exact(bins).enumerate() {
            for r in 1..bins - 1 {
                if row[r] >= floor && row[r] >= row[r - 1] && row[r] > row[r + 1] {
                    peaks.push((row[r], a, r));
                }
            }
        }
        peaks.sort_unstable_by(|a, b| b.cmp(a));
        let ranked = peaks.iter().map(|&(_, a, r)| {
            let (ny, nx) = normals[a];
            Line {
                nx,
                ny,
                rho: (r * 2) as f32 - radius as f32,
            }
        });
        let best = self.best_outline(ranked.clone(), min_area, None)?;
        if !self.cuts_print(best.quad) {
            return Some(best);
        }
        // Exclude the illustration before suppressing nearby lines: a strong
        // tilted line through the panel can mask a faint, straight paper edge.
        let outer = ranked.filter(|line| line.outside(best.quad));
        self.best_outline(outer, min_area, Some(best.quad))
            .filter(|d| !self.cuts_print(d.quad))
    }

    fn distinct_lines(&self, ranked: impl Iterator<Item = Line>) -> Vec<Line> {
        let center = (self.w as f32 * 0.5, self.h as f32 * 0.5);
        let mut lines: Vec<Line> = Vec::new();
        for Line { nx, ny, rho } in ranked {
            let centered = rho - nx * center.0 - ny * center.1;
            if lines.iter().any(|l| {
                let dot = l.nx * nx + l.ny * ny;
                dot.abs() > 0.989
                    && (centered - dot.signum() * (l.rho - l.nx * center.0 - l.ny * center.1)).abs()
                        < 8.0
            }) {
                continue;
            }
            lines.push(Line { nx, ny, rho });
            if lines.len() == 32 {
                break;
            }
        }
        lines
    }

    // Require sustained, consistently directed contrast across each side. A shadow
    // or occluder may break a side without invalidating the line through its two ends.
    fn edge_support(&self, a: Point, b: Point) -> (f32, f32) {
        let dx = b.x - a.x;
        let dy = b.y - a.y;
        let len = dx.hypot(dy);
        let nx = -dy * EDGE_HALF_SPAN / len;
        let ny = dx * EDGE_HALF_SPAN / len;
        let mut pos = 0.0;
        let mut neg = 0.0;
        for i in 0..20 {
            let t = (i as f32 + 0.5) / 20.0;
            let x = a.x + t * dx;
            let y = a.y + t * dy;
            let diff = (self.at(x + nx, y + ny) - self.at(x - nx, y - ny)) / EDGE_CONTRAST;
            pos += diff.clamp(0.0, 1.0);
            neg += (-diff).clamp(0.0, 1.0);
        }
        (pos / 20.0, neg / 20.0)
    }

    // A page edge normally ends at the corners. A cast shadow can keep the
    // same polarity well beyond the intersections with the other sides.
    fn edge_continuation(&self, a: Point, b: Point, polarity: f32) -> f32 {
        let (dx, dy) = (b.x - a.x, b.y - a.y);
        let len = dx.hypot(dy);
        let (tx, ty) = (dx / len, dy / len);
        let (nx, ny) = (-ty * EDGE_HALF_SPAN, tx * EDGE_HALF_SPAN);
        let spacing = (len * 0.04).clamp(4.0, 10.0);
        let mut sum = 0.0;
        for (end, sign) in [(a, -1.0), (b, 1.0)] {
            for i in 1..=4 {
                let distance = (4.0 + i as f32 * spacing) * sign;
                let (x, y) = (end.x + tx * distance, end.y + ty * distance);
                if x - nx.abs() >= 0.0
                    && x + nx.abs() < self.w as f32
                    && y - ny.abs() >= 0.0
                    && y + ny.abs() < self.h as f32
                {
                    let diff = polarity * (self.at(x + nx, y + ny) - self.at(x - nx, y - ny));
                    sum += (diff / EDGE_CONTRAST).clamp(0.0, 1.0);
                }
            }
        }
        sum / 8.0
    }

    // Look for a short dark stroke with light paper on BOTH sides. A shadow
    // or the outer edge of the sheet normally has just one light shoulder.
    fn outside_stroke(&self, x: f32, y: f32, nx: f32, ny: f32) -> f32 {
        let mut strongest = 0.0_f32;
        for r in 6..self.w.min(self.h) / 2 {
            let u = x + nx * r as f32;
            let v = y + ny * r as f32;
            if u < 0.0 || v < 0.0 || u >= self.w as f32 || v >= self.h as f32 {
                break;
            }
            let before = self.at(u - 4.0 * nx, v - 4.0 * ny);
            let after = self.at(u + 4.0 * nx, v + 4.0 * ny);
            if before.max(after) < 155.0 {
                break;
            }
            let paper = before.min(after);
            if paper >= 155.0 {
                strongest = strongest.max(paper - self.at(u, v));
            }
        }
        strongest
    }

    // Probe beyond the proposed cut for ink on light paper. Contrast alone
    // would also reject a real dark card on a plain light desk.
    fn cuts_print(&self, quad: Quad) -> bool {
        let points = quad.points();
        let depth = (self.w.min(self.h) / 4).min(96);
        for side in 0..4 {
            let a = points[side];
            let b = points[(side + 1) % 4];
            let (dx, dy) = (b.x - a.x, b.y - a.y);
            let len = a.distance(&b);
            let (nx, ny) = (dy / len, -dx / len);
            let mut printed = 0;
            let mut light_surround = 0;
            let mut dark_inside = 0;
            let mut paper_beyond = 0;
            for i in 0..16 {
                let t = (i as f32 + 0.5) / 16.0;
                let x = a.x + t * dx;
                let y = a.y + t * dy;
                let paper = self.at(x + nx * EDGE_HALF_SPAN, y + ny * EDGE_HALF_SPAN);
                let inside = self.at(x - nx * EDGE_HALF_SPAN, y - ny * EDGE_HALF_SPAN);
                if inside - paper >= EDGE_CONTRAST * 0.5 {
                    let far = self.at(x + nx * 4.0 * EDGE_HALF_SPAN, y + ny * 4.0 * EDGE_HALF_SPAN);
                    if far - paper > 0.6 * (inside - paper) {
                        paper_beyond += 1;
                    }
                }
                if paper < 155.0 {
                    continue;
                }
                light_surround += 1;
                if paper - inside >= EDGE_CONTRAST {
                    dark_inside += 1;
                }
                let mut strokes = 0;
                let mut ink = false;
                for r in 6..depth {
                    let u = x + nx * r as f32;
                    let v = y + ny * r as f32;
                    if u < 0.0 || v < 0.0 || u >= self.w as f32 || v >= self.h as f32 {
                        break;
                    }
                    let delta = paper - self.at(u, v);
                    if delta > 38.0 {
                        ink = true;
                    } else if ink && delta < 18.0 {
                        ink = false;
                        strokes += 1;
                        if strokes == 2 {
                            break;
                        }
                    }
                }
                printed += strokes;
            }
            if printed >= 15 || (light_surround >= 12 && printed >= 11) {
                return true;
            }
            // A printed rule can win even without an illustration. Require both
            // paper beyond the stripe and a side continuing past a corner:
            // textured desks can produce either signal on their own.
            if paper_beyond > 8
                && (self.edge_continuation(points[(side + 3) % 4], a, 1.0) > 0.25
                    || self.edge_continuation(b, points[(side + 2) % 4], 1.0) > 0.25)
            {
                return true;
            }
            // A single caption can be fainter than the repeated-ink threshold,
            // and a page number can fall between all sixteen rays. Only scan
            // densely for dark panels, not for bright pages on textured desks.
            if light_surround >= 12 && dark_inside >= 8 {
                let samples = len.ceil() as usize;
                let mut faint = 0;
                let mut dark_run = 0;
                for i in 0..samples {
                    let t = (i as f32 + 0.5) / samples as f32;
                    let contrast = self.outside_stroke(a.x + t * dx, a.y + t * dy, nx, ny);
                    faint += usize::from(contrast >= 16.0);
                    dark_run = if contrast >= 60.0 { dark_run + 1 } else { 0 };
                    if dark_run >= 3 || faint >= (samples / 8).max(8) {
                        return true;
                    }
                }
            }
        }
        false
    }

    fn best_outline(
        &self,
        ranked: impl Iterator<Item = Line>,
        min_area: f32,
        panel: Option<Quad>,
    ) -> Option<Detection> {
        let lines = self.distinct_lines(ranked);
        let mut pairs = Vec::new();
        for (i, &a) in lines.iter().enumerate() {
            for &b in &lines[i + 1..] {
                if a.alignment(b) > 0.82 {
                    pairs.push((a, b));
                }
            }
        }
        let frame = (self.w * self.h) as f32;
        // A quantized pair of lines can intersect just outside a nearly full frame.
        let margin = 2.0 + self.w.min(self.h) as f32 * 0.015;
        let mut best_score = 0.0;
        let mut best = None;
        for (i, &(a, c)) in pairs.iter().enumerate() {
            for &(b, d) in &pairs[i + 1..] {
                if [
                    a.alignment(b),
                    a.alignment(d),
                    c.alignment(b),
                    c.alignment(d),
                ]
                .into_iter()
                .any(|v| v > 0.80)
                {
                    continue;
                }
                let p = [
                    a.intersect(b),
                    b.intersect(c),
                    c.intersect(d),
                    d.intersect(a),
                ];
                if p.iter().any(|p| {
                    p.x < -margin
                        || p.y < -margin
                        || p.x > self.w as f32 + margin
                        || p.y > self.h as f32 + margin
                }) {
                    continue;
                }
                let quad = Quad::new(p[0], p[1], p[2], p[3]);
                let ratio = quad.area() / frame;
                if ratio < min_area || ratio > 1.01 || !quad.is_convex() {
                    continue;
                }
                let supports =
                    std::array::from_fn::<_, 4, _>(|j| self.edge_support(p[j], p[(j + 1) % 4]));
                for polarity in [true, false] {
                    let edges = supports.map(|(pos, neg)| if polarity { pos } else { neg });
                    let mean = edges.iter().sum::<f32>() * 0.25;
                    let worst = edges.into_iter().fold(1.0, f32::min);
                    if worst < 0.35 || mean < 0.68 {
                        continue;
                    }
                    let confidence = 0.7 * mean + 0.3 * worst;
                    let mut score = confidence * (0.45 + 0.55 * ratio.sqrt());
                    if score <= best_score {
                        continue;
                    }
                    let sign = if polarity { 1.0 } else { -1.0 };
                    let continuation = (0..4)
                        .map(|j| self.edge_continuation(p[j], p[(j + 1) % 4], sign))
                        .fold(0.0, f32::max);
                    score *= 1.0 - 0.25 * continuation;
                    if score <= best_score {
                        continue;
                    }
                    let quad = Quad::from_unordered(p);
                    if let Some(panel) = panel {
                        // A caption can masquerade as the missing bottom edge.
                        // Require four strong sides that stop at the corners.
                        if worst < 0.75 || continuation > 0.25 {
                            continue;
                        }
                        // No selected line crosses the panel, so testing one
                        // panel corner suffices to exclude disjoint boxes.
                        let outer = quad.points();
                        if !(0..4).all(|i| {
                            let (a, b) = (outer[i], outer[(i + 1) % 4]);
                            (b.x - a.x) * (panel.tl.y - a.y) > (b.y - a.y) * (panel.tl.x - a.x)
                        }) {
                            continue;
                        }
                    }
                    best_score = score;
                    best = Some(Detection { quad, confidence });
                }
            }
        }
        best
    }
}

fn refine_side(
    a: Point,
    b: Point,
    radius: f32,
    sample: &impl Fn(f32, f32) -> f32,
) -> Option<(Line, usize)> {
    let len = a.distance(&b);
    let (tx, ty) = ((b.x - a.x) / len, (b.y - a.y) / len);
    let (nx, ny) = (-ty, tx);
    // Fit normal displacement versus distance along the side. A second fit
    // discards text strokes and shadow boundaries that captured individual probes.
    let step = (radius / 16.0).max(0.5);
    let count = (radius / step).ceil() as i32;
    let mut hits = Vec::new();
    for i in 0..SIDE_PROBES {
        let t = (i as f32 + 0.5) / SIDE_PROBES as f32;
        let (x, y) = (a.x + t * (b.x - a.x), a.y + t * (b.y - a.y));
        let mut peak = 5.0;
        let mut offset = 0.0;
        for j in -count..=count {
            let r = j as f32 * step;
            let span = step.max(1.0);
            let diff = (sample(x + (r + span) * nx, y + (r + span) * ny)
                - sample(x + (r - span) * nx, y + (r - span) * ny))
            .abs();
            let weight = diff / (1.0 + 0.35 * (r / radius).abs());
            if weight > peak {
                peak = weight;
                offset = r;
            }
        }
        if peak > 5.0 {
            hits.push(((t - 0.5) * len, offset));
        }
    }
    let fit = |hits: &[(f32, f32)]| {
        let n = hits.len() as f32;
        let (mut x, mut y, mut xx, mut xy) = (0.0, 0.0, 0.0, 0.0);
        for &(t, r) in hits {
            x += t;
            y += r;
            xx += t * t;
            xy += t * r;
        }
        let slope = (n * xy - x * y) / (n * xx - x * x).max(1.0);
        (slope, (y - slope * x) / n.max(1.0))
    };
    let (slope, offset) = fit(&hits);
    hits.retain(|&(t, r)| (r - offset - slope * t).abs() <= (radius * 0.35).max(1.5));
    // Intersect the visible straight sections, not the edge of the occluder.
    // Never extrapolate an entire side from a small cluster of aligned ink.
    if hits.len() * 3 < SIDE_PROBES * 2 {
        return None;
    }
    let (slope, offset) = fit(&hits);
    let (nx, ny) = (nx - slope * tx, ny - slope * ty);
    Some((
        Line {
            nx,
            ny,
            rho: nx * (a.x + b.x) * 0.5 + ny * (a.y + b.y) * 0.5 + offset,
        },
        hits.len(),
    ))
}

fn detect(
    width: u32,
    height: u32,
    options: &DetectOptions,
    pixel: impl Fn(u32, u32) -> u8,
) -> Option<Detection> {
    if width.min(height) < 12
        || options.working_long_edge < 12
        || !(0.0..=1.0).contains(&options.min_area_ratio)
    {
        return None;
    }
    let scale =
        (options.working_long_edge.min(width.max(height)) as f64) / f64::from(width.max(height));
    let (w, h) = (
        (f64::from(width) * scale).round() as usize,
        (f64::from(height) * scale).round() as usize,
    );
    if w.min(h) < 12 || w.max(h) > 8192 || w.checked_mul(h)? > 16 * 1024 * 1024 {
        return None;
    }
    let (sx, sy) = (width as f32 / w as f32, height as f32 / h as f32);
    let plane = Plane::sampled(w, h, sx, sy, &pixel, width, height);
    let mut detection = plane.outline(options.min_area_ratio)?;
    let source = detection
        .quad
        .points()
        .map(|p| Point::new((p.x + 0.5) * sx - 0.5, (p.y + 0.5) * sy - 0.5));
    let sample = |x: f32, y: f32| {
        pixel(
            (x.round() as u32).min(width - 1),
            (y.round() as u32).min(height - 1),
        ) as f32
    };
    let scale = sx.max(sy);
    let fit = |i: usize| refine_side(source[i], source[(i + 1) % 4], 4.0 * scale, &sample);
    let fits = [fit(0)?, fit(1)?, fit(2)?, fit(3)?];
    let sides = fits.map(|(line, _)| line);
    let visible = fits.map(|(_, count)| count);
    let points = std::array::from_fn(|i| sides[(i + 3) % 4].intersect(sides[i]));
    if !points
        .iter()
        .zip(source)
        .all(|(a, b)| a.distance(&b) < 10.0 * scale)
    {
        return None;
    }
    // Two weak opposite sides are typical of a bowed sheet. Two adjacent
    // gaps can share a hidden corner, provided the other sides are strong.
    if (0..2).any(|i| visible[i].max(visible[i + 2]) * 5 < SIDE_PROBES * 4) {
        return None;
    }
    detection.confidence = detection
        .confidence
        .min(*visible.iter().min()? as f32 / SIDE_PROBES as f32);
    detection.quad = Quad::from_unordered(points.map(|p| {
        Point::new(
            p.x.clamp(0.0, (width - 1) as f32),
            p.y.clamp(0.0, (height - 1) as f32),
        )
    }));
    if !detection.quad.is_convex()
        || detection.quad.area() < options.min_area_ratio * width as f32 * height as f32
    {
        return None;
    }
    Some(detection)
}
