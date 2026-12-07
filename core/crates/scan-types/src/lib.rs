//! Plain shared data types of the ScanWorkshop core.
//!
//! All coordinates are image pixel coordinates: origin at the top-left corner,
//! `x` to the right, `y` down.

/// A point in image pixel coordinates.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Point {
    pub x: f32,
    pub y: f32,
}

impl Point {
    pub const fn new(x: f32, y: f32) -> Self {
        Self { x, y }
    }

    pub fn distance(&self, other: &Point) -> f32 {
        (self.x - other.x).hypot(self.y - other.y)
    }
}

/// A quadrilateral whose corners are named as they appear in the image:
/// top-left, top-right, bottom-right, bottom-left (clockwise on screen).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Quad {
    pub tl: Point,
    pub tr: Point,
    pub br: Point,
    pub bl: Point,
}

impl Quad {
    pub const fn new(tl: Point, tr: Point, br: Point, bl: Point) -> Self {
        Self { tl, tr, br, bl }
    }

    /// The quad covering a whole `width` x `height` image.
    pub fn full(width: u32, height: u32) -> Self {
        let (w, h) = (width as f32, height as f32);
        Self::new(
            Point::new(0.0, 0.0),
            Point::new(w, 0.0),
            Point::new(w, h),
            Point::new(0.0, h),
        )
    }

    /// Builds a quad from four corners given in any order.
    ///
    /// Corners are sorted clockwise around their centroid, then rotated so the
    /// corner closest to the image origin comes first.
    pub fn from_unordered(points: [Point; 4]) -> Self {
        let cx = points.iter().map(|p| p.x).sum::<f32>() / 4.0;
        let cy = points.iter().map(|p| p.y).sum::<f32>() / 4.0;
        let mut sorted = points;
        sorted.sort_by(|a, b| {
            let (aa, ab) = ((a.y - cy).atan2(a.x - cx), (b.y - cy).atan2(b.x - cx));
            aa.total_cmp(&ab)
        });
        let first = (0..4)
            .min_by(|&i, &j| (sorted[i].x + sorted[i].y).total_cmp(&(sorted[j].x + sorted[j].y)))
            .unwrap_or(0);
        Self::new(
            sorted[first],
            sorted[(first + 1) % 4],
            sorted[(first + 2) % 4],
            sorted[(first + 3) % 4],
        )
    }

    /// Corners in the order top-left, top-right, bottom-right, bottom-left.
    pub fn points(&self) -> [Point; 4] {
        [self.tl, self.tr, self.br, self.bl]
    }

    /// Unsigned area (shoelace formula).
    pub fn area(&self) -> f32 {
        let p = self.points();
        let twice: f32 = (0..4)
            .map(|i| {
                let (a, b) = (p[i], p[(i + 1) % 4]);
                a.x * b.y - b.x * a.y
            })
            .sum();
        twice.abs() / 2.0
    }

    /// True when all turns have the same sign, i.e. the quad is a convex,
    /// non-self-intersecting polygon.
    pub fn is_convex(&self) -> bool {
        let p = self.points();
        let mut sign = 0.0f32;
        for i in 0..4 {
            let (a, b, c) = (p[i], p[(i + 1) % 4], p[(i + 2) % 4]);
            let cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
            if cross == 0.0 {
                return false;
            }
            if sign == 0.0 {
                sign = cross.signum();
            } else if cross.signum() != sign {
                return false;
            }
        }
        true
    }

    /// Scales both axes, e.g. to map a quad found on a downscaled frame back
    /// to the full-resolution image.
    pub fn scaled(&self, sx: f32, sy: f32) -> Self {
        let s = |p: Point| Point::new(p.x * sx, p.y * sy);
        Self::new(s(self.tl), s(self.tr), s(self.br), s(self.bl))
    }
}

/// One line of text positioned on a page image, as produced by OCR and
/// consumed by the searchable-PDF writer.
#[derive(Debug, Clone, PartialEq)]
pub struct TextLine {
    pub text: String,
    /// Outline of the line; `bl -> br` is the reading baseline direction.
    pub quad: Quad,
    /// Recognition confidence in `0.0..=1.0`.
    pub confidence: f32,
}

#[cfg(test)]
mod tests {
    use super::*;

    fn p(x: f32, y: f32) -> Point {
        Point::new(x, y)
    }

    #[test]
    fn from_unordered_names_corners_by_position() {
        let expected = Quad::new(
            p(10.0, 20.0),
            p(200.0, 30.0),
            p(210.0, 300.0),
            p(5.0, 280.0),
        );
        let pts = expected.points();
        for perm in [[2, 0, 3, 1], [3, 2, 1, 0], [1, 3, 0, 2], [0, 1, 2, 3]] {
            let shuffled = [pts[perm[0]], pts[perm[1]], pts[perm[2]], pts[perm[3]]];
            assert_eq!(Quad::from_unordered(shuffled), expected);
        }
    }

    #[test]
    fn area_and_convexity() {
        let q = Quad::full(40, 30);
        assert_eq!(q.area(), 1200.0);
        assert!(q.is_convex());
        let bow_tie = Quad::new(p(0.0, 0.0), p(10.0, 10.0), p(10.0, 0.0), p(0.0, 10.0));
        assert!(!bow_tie.is_convex());
        let dart = Quad::new(p(0.0, 0.0), p(10.0, 0.0), p(2.0, 2.0), p(0.0, 10.0));
        assert!(!dart.is_convex());
    }

    #[test]
    fn scaled_maps_back_to_full_resolution() {
        let q = Quad::full(100, 50).scaled(4.0, 2.0);
        assert_eq!(q.br, p(400.0, 100.0));
        assert_eq!(q.area(), 40_000.0);
    }
}
