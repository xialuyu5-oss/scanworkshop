//! Geometric reading-order sorting for OCR text lines.
//!
//! Handles single-column horizontal text, multi-column prose (via X-projection
//! gutter clustering with full-width header/footer separation), tabular grids
//! (row-by-row left-to-right), and vertical CJK / Japanese text (columns
//! ordered right-to-left, top-to-bottom within each column).

use scan_types::{Quad, TextLine};

const MAX_RECURSION_DEPTH: usize = 16;

/// Sorts recognised [`TextLine`]s into reading order in place.
///
/// Uses both bounding-quad geometry and text script cues (for vertical CJK
/// layouts) so horizontal paragraphs, multi-column articles, tables, and
/// vertical Japanese/Chinese pages produce natural copy/read order.
pub fn sort_reading_order(lines: &mut [TextLine]) {
    if lines.len() <= 1 {
        return;
    }
    let items: Vec<BoxMetrics> = lines
        .iter()
        .enumerate()
        .map(|(index, line)| BoxMetrics::new(index, &line.quad, Some(&line.text)))
        .collect();
    let order = compute_order(&items);
    apply_permutation(lines, &order);
}

/// Sorts detected [`Quad`]s into approximate reading order before recognition.
pub(crate) fn sort_quads_reading_order(boxes: &mut [Quad]) {
    if boxes.len() <= 1 {
        return;
    }
    let items: Vec<BoxMetrics> = boxes
        .iter()
        .enumerate()
        .map(|(index, quad)| BoxMetrics::new(index, quad, None))
        .collect();
    let order = compute_order(&items);
    apply_permutation(boxes, &order);
}

#[derive(Debug, Clone, Copy)]
struct BoxMetrics {
    index: usize,
    left: f32,
    right: f32,
    top: f32,
    bottom: f32,
    cx: f32,
    cy: f32,
    bbox_w: f32,
    bbox_h: f32,
    /// Line thickness along the minor axis for horizontal lines (robust to mild skew).
    line_h: f32,
    /// Width-to-height aspect ratio along the quad's edges.
    aspect_h: f32,
    is_vertical: bool,
    is_horizontal: bool,
    has_text: bool,
    has_cjk: bool,
}

impl BoxMetrics {
    fn new(index: usize, quad: &Quad, text: Option<&str>) -> Self {
        let points = quad.points();
        let left = points.iter().map(|p| p.x).fold(f32::INFINITY, f32::min);
        let right = points.iter().map(|p| p.x).fold(f32::NEG_INFINITY, f32::max);
        let top = points.iter().map(|p| p.y).fold(f32::INFINITY, f32::min);
        let bottom = points.iter().map(|p| p.y).fold(f32::NEG_INFINITY, f32::max);
        let bbox_w = (right - left).max(0.0);
        let bbox_h = (bottom - top).max(0.0);
        let cx = 0.5 * (left + right);
        let cy = 0.5 * (top + bottom);

        let edge_w = quad.tl.distance(&quad.tr).max(quad.bl.distance(&quad.br));
        let edge_h = quad.tl.distance(&quad.bl).max(quad.tr.distance(&quad.br));
        let line_h = edge_h.min(bbox_h).max(1e-3);
        let line_w = edge_w.max(bbox_w);
        let aspect_h = line_w / line_h;

        let is_vertical = bbox_h >= 1.35 * bbox_w.max(1e-3);
        let is_horizontal = bbox_w >= 1.35 * bbox_h.max(1e-3);

        let (has_text, has_cjk) = match text {
            Some(s) => {
                let trimmed = s.trim();
                (!trimmed.is_empty(), trimmed.chars().any(is_cjk_char))
            }
            None => (false, false),
        };

        Self {
            index,
            left,
            right,
            top,
            bottom,
            cx,
            cy,
            bbox_w,
            bbox_h,
            line_h,
            aspect_h,
            is_vertical,
            is_horizontal,
            has_text,
            has_cjk,
        }
    }

    fn area(&self) -> f32 {
        self.bbox_w * self.bbox_h
    }
}

fn is_cjk_char(ch: char) -> bool {
    matches!(
        ch as u32,
        0x2E80..=0x2EFF   // CJK Radicals Supplement
        | 0x2F00..=0x2FDF // Kangxi Radicals
        | 0x3000..=0x303F // CJK Symbols and Punctuation
        | 0x3040..=0x309F // Hiragana
        | 0x30A0..=0x30FF // Katakana
        | 0x3100..=0x312F // Bopomofo
        | 0x31F0..=0x31FF // Katakana Phonetic Extensions
        | 0x3400..=0x4DBF // CJK Unified Ideographs Extension A
        | 0x4E00..=0x9FFF // CJK Unified Ideographs
        | 0xAC00..=0xD7AF // Hangul Syllables
        | 0xF900..=0xFAFF // CJK Compatibility Ideographs
        | 0xFE10..=0xFE1F // Vertical Forms
        | 0xFE30..=0xFE4F // CJK Compatibility Forms
        | 0xFF00..=0xFFEF // Halfwidth and Fullwidth Forms
        | 0x20000..=0x2FA1F // CJK Extensions B..F & Compatibility Supplement
    )
}

fn compute_order(items: &[BoxMetrics]) -> Vec<usize> {
    let mut out = Vec::with_capacity(items.len());
    sort_region(items, &mut out, 0);
    out
}

fn sort_region(items: &[BoxMetrics], out: &mut Vec<usize>, depth: usize) {
    if items.is_empty() {
        return;
    }
    if items.len() == 1 {
        out.push(items[0].index);
        return;
    }
    if depth >= MAX_RECURSION_DEPTH {
        sort_horizontal_rows(items, out);
        return;
    }

    let v_count = items.iter().filter(|b| b.is_vertical).count();
    let h_count = items.iter().filter(|b| b.is_horizontal).count();

    // Separate mixed horizontal and vertical bands (for example, a horizontal
    // title or footer paired with a vertical Japanese body).
    if v_count > 0 && h_count > 0 {
        if let Some(bands) = split_orientation_bands(items) {
            for band in bands {
                sort_region(&band, out, depth + 1);
            }
            return;
        }
    }

    let v_area: f32 = items
        .iter()
        .filter(|b| b.is_vertical)
        .map(BoxMetrics::area)
        .sum();
    let h_area: f32 = items
        .iter()
        .filter(|b| b.is_horizontal)
        .map(BoxMetrics::area)
        .sum();
    let is_vertical_band = v_count > 0 && v_count >= h_count && v_area >= h_area;
    let any_has_text = items.iter().any(|b| b.has_text);
    let any_has_cjk = items.iter().any(|b| b.has_cjk);

    if is_vertical_band && (any_has_cjk || !any_has_text) {
        sort_vertical_rtl(items, out);
        return;
    }

    sort_horizontal(items, out, depth);
}

/// Splits a mixed horizontal/vertical region along non-overlapping Y gaps into
/// contiguous bands of uniform dominant orientation.
fn split_orientation_bands(items: &[BoxMetrics]) -> Option<Vec<Vec<BoxMetrics>>> {
    let mut sorted = items.to_vec();
    sorted.sort_by(|a, b| a.top.total_cmp(&b.top).then(a.index.cmp(&b.index)));

    let mut slices: Vec<Vec<BoxMetrics>> = Vec::new();
    let mut cur_bottom = f32::NEG_INFINITY;
    for item in sorted {
        if slices.is_empty() || item.top > cur_bottom {
            cur_bottom = item.bottom;
            slices.push(vec![item]);
        } else {
            cur_bottom = cur_bottom.max(item.bottom);
            slices.last_mut().unwrap().push(item);
        }
    }
    if slices.len() < 2 {
        return None;
    }

    let orientations: Vec<Option<bool>> = slices
        .iter()
        .map(|slice| {
            let v = slice.iter().filter(|b| b.is_vertical).count();
            let h = slice.iter().filter(|b| b.is_horizontal).count();
            if v == 0 && h == 0 {
                None
            } else {
                Some(v > h)
            }
        })
        .collect();

    let has_v = orientations.contains(&Some(true));
    let has_h = orientations.contains(&Some(false));
    if !(has_v && has_h) {
        return None;
    }

    // Resolve neutral (single-character square) slices from their neighbours.
    let mut resolved = vec![false; slices.len()];
    for i in 0..slices.len() {
        resolved[i] = orientations[i]
            .or_else(|| orientations[i + 1..].iter().copied().flatten().next())
            .or_else(|| orientations[..i].iter().rev().copied().flatten().next())
            .unwrap_or(false);
    }

    let mut bands: Vec<Vec<BoxMetrics>> = Vec::new();
    let mut prev_orient: Option<bool> = None;
    for (slice, orient) in slices.into_iter().zip(resolved) {
        if prev_orient == Some(orient) {
            bands.last_mut().unwrap().extend(slice);
        } else {
            bands.push(slice);
            prev_orient = Some(orient);
        }
    }

    (bands.len() >= 2).then_some(bands)
}

/// Sorts vertical CJK / Japanese text: upper-to-lower tiers when separated by a
/// full-width horizontal gap, columns right-to-left within each tier, and
/// top-to-bottom within each column.
fn sort_vertical_rtl(items: &[BoxMetrics], out: &mut Vec<usize>) {
    let median_col_w = {
        let mut ws: Vec<f32> = items
            .iter()
            .filter(|b| b.is_vertical)
            .map(|b| b.bbox_w)
            .collect();
        if ws.is_empty() {
            ws = items.iter().map(|b| b.bbox_w).collect();
        }
        percentile(&mut ws, 0.5).max(1.0)
    };
    let tier_gap = (0.8 * median_col_w).max(4.0);

    // Partition into horizontal tiers (上下二段組) only where all columns stop
    // across a clean horizontal gap.
    let mut by_top = items.to_vec();
    by_top.sort_by(|a, b| a.top.total_cmp(&b.top).then(a.index.cmp(&b.index)));

    let mut tiers: Vec<Vec<BoxMetrics>> = Vec::new();
    let mut max_bottom = f32::NEG_INFINITY;
    for item in by_top {
        if tiers.is_empty() || item.top - max_bottom >= tier_gap {
            max_bottom = item.bottom;
            tiers.push(vec![item]);
        } else {
            max_bottom = max_bottom.max(item.bottom);
            tiers.last_mut().unwrap().push(item);
        }
    }

    for mut tier in tiers {
        // Cluster into vertical columns sweeping right-to-left.
        tier.sort_by(|a, b| {
            b.cx.total_cmp(&a.cx)
                .then(a.top.total_cmp(&b.top))
                .then(a.index.cmp(&b.index))
        });

        struct VerticalColumn {
            items: Vec<BoxMetrics>,
            cx_sum: f32,
            min_left: f32,
            max_right: f32,
            w_sum: f32,
        }

        impl VerticalColumn {
            fn mean_cx(&self) -> f32 {
                self.cx_sum / self.items.len() as f32
            }

            fn mean_w(&self) -> f32 {
                self.w_sum / self.items.len() as f32
            }
        }

        let mut columns: Vec<VerticalColumn> = Vec::new();

        for item in tier {
            let best_col = columns
                .iter()
                .enumerate()
                .filter(|(_, col)| {
                    let ref_w = col.mean_w().min(item.bbox_w).max(1e-3);
                    let x_ov =
                        (col.max_right.min(item.right) - col.min_left.max(item.left)).max(0.0);
                    let x_aligned =
                        x_ov >= 0.5 * ref_w || (col.mean_cx() - item.cx).abs() <= 0.5 * ref_w;
                    if !x_aligned {
                        return false;
                    }
                    // Stacked segments in the same vertical column should not
                    // heavily overlap in Y.
                    col.items.iter().all(|existing| {
                        let y_ov = vertical_overlap(existing, &item);
                        y_ov < 0.5 * existing.bbox_h.min(item.bbox_h)
                    })
                })
                .min_by(|(_, a), (_, b)| {
                    (a.mean_cx() - item.cx)
                        .abs()
                        .total_cmp(&(b.mean_cx() - item.cx).abs())
                })
                .map(|(idx, _)| idx);

            if let Some(idx) = best_col {
                let col = &mut columns[idx];
                col.cx_sum += item.cx;
                col.w_sum += item.bbox_w;
                col.min_left = col.min_left.min(item.left);
                col.max_right = col.max_right.max(item.right);
                col.items.push(item);
            } else {
                columns.push(VerticalColumn {
                    cx_sum: item.cx,
                    min_left: item.left,
                    max_right: item.right,
                    w_sum: item.bbox_w,
                    items: vec![item],
                });
            }
        }

        columns.sort_by(|a, b| b.mean_cx().total_cmp(&a.mean_cx()));
        for mut col in columns {
            col.items.sort_by(|a, b| {
                a.cy.total_cmp(&b.cy)
                    .then(b.cx.total_cmp(&a.cx))
                    .then(a.index.cmp(&b.index))
            });
            for item in col.items {
                out.push(item.index);
            }
        }
    }
}

fn sort_horizontal(items: &[BoxMetrics], out: &mut Vec<usize>, depth: usize) {
    if items.len() <= 1 {
        if let Some(item) = items.first() {
            out.push(item.index);
        }
        return;
    }

    let mut heights: Vec<f32> = items.iter().map(|b| b.line_h).collect();
    let median_h = percentile(&mut heights, 0.5).max(1.0);
    let min_x = items.iter().map(|b| b.left).fold(f32::INFINITY, f32::min);
    let max_x = items
        .iter()
        .map(|b| b.right)
        .fold(f32::NEG_INFINITY, f32::max);
    let span_x = (max_x - min_x).max(0.0);

    if span_x <= 1e-3 {
        sort_horizontal_rows(items, out);
        return;
    }

    // Build X-projection clusters from non-spanning lines so full-width titles
    // or footers do not hide the column gutters underneath them.
    let narrow: Vec<BoxMetrics> = items
        .iter()
        .copied()
        .filter(|b| b.bbox_w < 0.58 * span_x)
        .collect();
    if narrow.len() < 2 {
        sort_horizontal_rows(items, out);
        return;
    }

    let gutter_min = (0.6 * median_h).max(4.0);
    let x_clusters = cluster_x_intervals(&narrow, gutter_min);
    if x_clusters.len() < 2 {
        sort_horizontal_rows(items, out);
        return;
    }

    let gutter_mids: Vec<f32> = x_clusters
        .windows(2)
        .map(|pair| 0.5 * (pair[0].1 + pair[1].0))
        .collect();

    let (spanners, others): (Vec<BoxMetrics>, Vec<BoxMetrics>) = items
        .iter()
        .copied()
        .partition(|b| gutter_mids.iter().any(|&mid| b.left < mid && b.right > mid));

    // Peel off full-width headers/headings/footers and recurse on each band
    // between them.
    if !spanners.is_empty() {
        if others.is_empty() {
            sort_horizontal_rows(items, out);
            return;
        }
        let spanner_rows = group_horizontal_rows(&spanners);
        let num_rows = spanner_rows.len();
        let mut slots: Vec<Vec<BoxMetrics>> = vec![Vec::new(); num_rows + 1];
        let mut row_buckets: Vec<Vec<BoxMetrics>> = spanner_rows;

        let row_bounds: Vec<(f32, f32)> = row_buckets
            .iter()
            .map(|row| {
                let top = row.iter().map(|b| b.top).fold(f32::INFINITY, f32::min);
                let bot = row
                    .iter()
                    .map(|b| b.bottom)
                    .fold(f32::NEG_INFINITY, f32::max);
                (top, bot)
            })
            .collect();

        for item in others {
            let mut placed = false;
            for (j, &(r_top, r_bot)) in row_bounds.iter().enumerate() {
                let on_same_row = row_buckets[j].iter().any(|s| same_horizontal_row(s, &item));
                if on_same_row || (item.cy >= r_top && item.cy <= r_bot) {
                    row_buckets[j].push(item);
                    placed = true;
                    break;
                }
                if item.cy < r_top {
                    slots[j].push(item);
                    placed = true;
                    break;
                }
            }
            if !placed {
                slots[num_rows].push(item);
            }
        }

        for j in 0..num_rows {
            if !slots[j].is_empty() {
                sort_region(&slots[j], out, depth + 1);
            }
            sort_horizontal_rows(&row_buckets[j], out);
        }
        if !slots[num_rows].is_empty() {
            sort_region(&slots[num_rows], out, depth + 1);
        }
        return;
    }

    // No spanners cross the gutters: assign items to their X clusters and
    // decide between multi-column prose (column-by-column) and a table
    // (row-by-row).
    let mut columns: Vec<Vec<BoxMetrics>> = vec![Vec::new(); x_clusters.len()];
    for &item in items {
        let idx = x_clusters
            .iter()
            .enumerate()
            .min_by(|(_, &(l1, r1)), (_, &(l2, r2))| {
                let d1 = interval_distance(item.cx, l1, r1);
                let d2 = interval_distance(item.cx, l2, r2);
                d1.total_cmp(&d2)
            })
            .map(|(i, _)| i)
            .unwrap_or(0);
        columns[idx].push(item);
    }
    columns.retain(|c| !c.is_empty());

    if columns.len() < 2 {
        sort_horizontal_rows(items, out);
        return;
    }

    if is_multi_column_prose(items, &columns) {
        for col in columns {
            sort_region(&col, out, depth + 1);
        }
    } else {
        sort_horizontal_rows(items, out);
    }
}

/// Decides whether clean X-clustered bands represent multi-column prose (read
/// column-by-column) rather than a tabular grid (read row-by-row).
fn is_multi_column_prose(all_items: &[BoxMetrics], columns: &[Vec<BoxMetrics>]) -> bool {
    let k = columns.len();
    if k < 2 {
        return false;
    }

    let mut col_rows = Vec::with_capacity(k);
    let mut col_p75_aspect = Vec::with_capacity(k);
    let mut col_spans = Vec::with_capacity(k);

    for col in columns {
        col_rows.push(group_horizontal_rows(col).len());
        let mut aspects: Vec<f32> = col.iter().map(|b| b.aspect_h).collect();
        col_p75_aspect.push(percentile(&mut aspects, 0.75));
        let left = col.iter().map(|b| b.left).fold(f32::INFINITY, f32::min);
        let right = col
            .iter()
            .map(|b| b.right)
            .fold(f32::NEG_INFINITY, f32::max);
        col_spans.push((left, right));
    }

    let min_col_p75_aspect = col_p75_aspect.iter().copied().fold(f32::INFINITY, f32::min);
    let cols_with_multi_rows = col_rows.iter().filter(|&&r| r >= 2).count();
    let max_col_rows = col_rows.iter().copied().max().unwrap_or(0);

    // Require vertical depth so a single split line is never misclassified as
    // columns, while still supporting a trailing last-page right column with a
    // single wide prose line next to a full left column.
    let has_depth = cols_with_multi_rows >= 2 || (max_col_rows >= 3 && min_col_p75_aspect >= 6.0);
    if !has_depth {
        return false;
    }

    // Measure how tightly rows align across multiple columns (high in tables).
    let visual_rows = group_horizontal_rows(all_items);
    let multi_col_rows = visual_rows
        .iter()
        .filter(|row| {
            let mut first_col: Option<usize> = None;
            for item in *row {
                let col_idx = col_spans
                    .iter()
                    .enumerate()
                    .min_by(|(_, &(l1, r1)), (_, &(l2, r2))| {
                        interval_distance(item.cx, l1, r1)
                            .total_cmp(&interval_distance(item.cx, l2, r2))
                    })
                    .map(|(i, _)| i);
                if let Some(ci) = col_idx {
                    if let Some(prev) = first_col {
                        if prev != ci {
                            return true;
                        }
                    } else {
                        first_col = Some(ci);
                    }
                }
            }
            false
        })
        .count();
    let row_alignment_ratio = multi_col_rows as f32 / visual_rows.len().max(1) as f32;

    let prose_wide = match k {
        2 => min_col_p75_aspect >= 5.5,
        3 => {
            if row_alignment_ratio >= 0.75 {
                min_col_p75_aspect >= 8.5
            } else {
                min_col_p75_aspect >= 5.5
            }
        }
        _ => row_alignment_ratio < 0.5 && min_col_p75_aspect >= 8.5,
    };
    if !prose_wide {
        return false;
    }

    // Typographic column gutters are narrower than the adjacent columns; sparse
    // tables leave wide horizontal whitespace between short cells.
    if row_alignment_ratio >= 0.4 {
        for pair in col_spans.windows(2) {
            let gutter = (pair[1].0 - pair[0].1).max(0.0);
            let left_w = (pair[0].1 - pair[0].0).max(1e-3);
            let right_w = (pair[1].1 - pair[1].0).max(1e-3);
            if gutter > 0.65 * left_w.min(right_w) {
                return false;
            }
        }
    }

    true
}

fn cluster_x_intervals(items: &[BoxMetrics], gutter_min: f32) -> Vec<(f32, f32)> {
    let mut intervals: Vec<(f32, f32)> = items.iter().map(|b| (b.left, b.right)).collect();
    intervals.sort_by(|a, b| a.0.total_cmp(&b.0).then(a.1.total_cmp(&b.1)));

    let mut merged: Vec<(f32, f32)> = Vec::new();
    for (left, right) in intervals {
        if let Some(last) = merged.last_mut() {
            if left - last.1 < gutter_min {
                last.1 = last.1.max(right);
                continue;
            }
        }
        merged.push((left, right));
    }
    merged
}

fn group_horizontal_rows(items: &[BoxMetrics]) -> Vec<Vec<BoxMetrics>> {
    let mut sorted = items.to_vec();
    sorted.sort_by(|a, b| a.cy.total_cmp(&b.cy).then(a.index.cmp(&b.index)));

    let mut rows: Vec<Vec<BoxMetrics>> = Vec::new();
    let mut start = 0;
    while start < sorted.len() {
        let anchor = sorted[start];
        let mut end = start + 1;
        while let Some(next) = sorted.get(end) {
            if !same_horizontal_row(&anchor, next) {
                break;
            }
            end += 1;
        }
        rows.push(sorted[start..end].to_vec());
        start = end;
    }
    rows
}

fn sort_horizontal_rows(items: &[BoxMetrics], out: &mut Vec<usize>) {
    let mut rows = group_horizontal_rows(items);
    for row in &mut rows {
        row.sort_by(|a, b| {
            a.left
                .total_cmp(&b.left)
                .then(a.cy.total_cmp(&b.cy))
                .then(a.index.cmp(&b.index))
        });
        for item in row.iter() {
            out.push(item.index);
        }
    }
}

fn same_horizontal_row(a: &BoxMetrics, b: &BoxMetrics) -> bool {
    let min_h = a.line_h.min(b.line_h);
    let cy_close = (b.cy - a.cy).abs() <= 0.5 * min_h;
    let y_ov = vertical_overlap(a, b) >= 0.5 * a.bbox_h.min(b.bbox_h);
    cy_close || y_ov
}

fn vertical_overlap(a: &BoxMetrics, b: &BoxMetrics) -> f32 {
    (a.bottom.min(b.bottom) - a.top.max(b.top)).max(0.0)
}

fn interval_distance(x: f32, left: f32, right: f32) -> f32 {
    if x < left {
        left - x
    } else if x > right {
        x - right
    } else {
        0.0
    }
}

fn percentile(values: &mut [f32], q: f32) -> f32 {
    if values.is_empty() {
        return 0.0;
    }
    values.sort_by(f32::total_cmp);
    let idx = ((values.len() - 1) as f32 * q).round() as usize;
    values[idx.min(values.len() - 1)]
}

fn apply_permutation<T>(slice: &mut [T], order: &[usize]) {
    debug_assert_eq!(slice.len(), order.len());
    // Compute inverse position for each element and swap into place in O(n).
    let mut pos: Vec<usize> = (0..slice.len()).collect();
    let mut cur: Vec<usize> = (0..slice.len()).collect();
    for (target_slot, &orig_idx) in order.iter().enumerate() {
        let current_slot = pos[orig_idx];
        if current_slot != target_slot {
            slice.swap(target_slot, current_slot);
            let displaced_orig = cur[target_slot];
            cur.swap(target_slot, current_slot);
            pos[orig_idx] = target_slot;
            pos[displaced_orig] = current_slot;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use scan_types::Point;

    fn rect_quad(x0: f32, y0: f32, x1: f32, y1: f32) -> Quad {
        Quad::new(
            Point::new(x0, y0),
            Point::new(x1, y0),
            Point::new(x1, y1),
            Point::new(x0, y1),
        )
    }

    fn text_line(text: &str, x0: f32, y0: f32, x1: f32, y1: f32) -> TextLine {
        TextLine {
            text: text.to_string(),
            quad: rect_quad(x0, y0, x1, y1),
            confidence: 0.99,
        }
    }

    #[test]
    fn two_column_article_with_title_and_footer_reads_column_by_column() {
        let mut lines = vec![
            text_line("R2 right column second line", 540.0, 160.0, 950.0, 184.0),
            text_line("Footer page 1 of 4", 60.0, 360.0, 950.0, 384.0),
            text_line("L3 left column third line", 60.0, 200.0, 460.0, 224.0),
            text_line("R1 right column first line", 540.0, 120.0, 950.0, 144.0),
            text_line("L1 left column first line", 60.0, 120.0, 460.0, 144.0),
            text_line(
                "Document Title Spanning Both Columns",
                60.0,
                40.0,
                950.0,
                76.0,
            ),
            text_line("R3 right column third line", 540.0, 200.0, 950.0, 224.0),
            text_line("L2 left column second line", 60.0, 160.0, 460.0, 184.0),
            text_line("L4 short end", 60.0, 240.0, 180.0, 264.0),
            text_line("R4 right end", 540.0, 240.0, 720.0, 264.0),
        ];

        sort_reading_order(&mut lines);
        let texts: Vec<&str> = lines.iter().map(|l| l.text.as_str()).collect();
        assert_eq!(
            texts,
            vec![
                "Document Title Spanning Both Columns",
                "L1 left column first line",
                "L2 left column second line",
                "L3 left column third line",
                "L4 short end",
                "R1 right column first line",
                "R2 right column second line",
                "R3 right column third line",
                "R4 right end",
                "Footer page 1 of 4",
            ]
        );
    }

    #[test]
    fn two_column_chinese_with_mid_section_heading() {
        let mut lines = vec![
            text_line("下栏右一继续正文内容展示", 540.0, 320.0, 940.0, 344.0),
            text_line("上栏左一这是一段双栏中文", 50.0, 80.0, 450.0, 104.0),
            text_line("下栏左一进入下半部分正文", 50.0, 320.0, 450.0, 344.0),
            text_line(
                "第二节 全宽居中章节小标题横跨两栏",
                50.0,
                240.0,
                940.0,
                272.0,
            ),
            text_line("上栏右一第二栏第一行正文", 540.0, 80.0, 940.0, 104.0),
            text_line("下栏左二下半部分第二行文", 50.0, 360.0, 450.0, 384.0),
            text_line("上栏左二紧接着左栏第二行", 50.0, 120.0, 450.0, 144.0),
            text_line("下栏右二下半部分右栏结束", 540.0, 360.0, 940.0, 384.0),
            text_line("上栏右二第二栏第二行正文", 540.0, 120.0, 940.0, 144.0),
        ];

        sort_reading_order(&mut lines);
        let texts: Vec<&str> = lines.iter().map(|l| l.text.as_str()).collect();
        assert_eq!(
            texts,
            vec![
                "上栏左一这是一段双栏中文",
                "上栏左二紧接着左栏第二行",
                "上栏右一第二栏第一行正文",
                "上栏右二第二栏第二行正文",
                "第二节 全宽居中章节小标题横跨两栏",
                "下栏左一进入下半部分正文",
                "下栏左二下半部分第二行文",
                "下栏右一继续正文内容展示",
                "下栏右二下半部分右栏结束",
            ]
        );
    }

    #[test]
    fn vertical_japanese_reads_right_to_left_and_top_to_bottom() {
        let mut lines = vec![
            text_line("とんと見当がつかぬ", 620.0, 120.0, 656.0, 640.0),
            text_line("名前はまだ無い", 780.0, 390.0, 816.0, 640.0),
            text_line("吾輩は猫である", 782.0, 120.0, 818.0, 360.0),
            text_line("横書きタイトル", 560.0, 30.0, 860.0, 64.0),
            text_line("どこで生れたか", 700.0, 120.0, 736.0, 640.0),
            text_line("1 / 10", 670.0, 700.0, 750.0, 724.0),
        ];

        sort_reading_order(&mut lines);
        let texts: Vec<&str> = lines.iter().map(|l| l.text.as_str()).collect();
        assert_eq!(
            texts,
            vec![
                "横書きタイトル",
                "吾輩は猫である",
                "名前はまだ無い",
                "どこで生れたか",
                "とんと見当がつかぬ",
                "1 / 10",
            ]
        );
    }

    #[test]
    fn vertical_japanese_two_tier_layout_reads_upper_then_lower_rtl() {
        let mut lines = vec![
            text_line("下段左", 620.0, 480.0, 656.0, 760.0),
            text_line("上段左", 620.0, 80.0, 656.0, 360.0),
            text_line("下段右", 740.0, 480.0, 776.0, 760.0),
            text_line("上段右", 740.0, 80.0, 776.0, 360.0),
            text_line("上段中", 680.0, 80.0, 716.0, 360.0),
            text_line("下段中", 680.0, 480.0, 716.0, 760.0),
        ];

        sort_reading_order(&mut lines);
        let texts: Vec<&str> = lines.iter().map(|l| l.text.as_str()).collect();
        assert_eq!(
            texts,
            vec!["上段右", "上段中", "上段左", "下段右", "下段中", "下段左"]
        );
    }

    #[test]
    fn simple_three_column_table_reads_row_by_row_left_to_right() {
        let mut lines = vec![
            text_line("1350", 520.0, 262.0, 600.0, 286.0),
            text_line("扫描仪", 60.0, 160.0, 150.0, 184.0),
            text_line("金额", 520.0, 110.0, 580.0, 134.0),
            text_line("5", 320.0, 211.0, 345.0, 235.0),
            text_line("项目", 60.0, 112.0, 120.0, 136.0),
            text_line("1200", 520.0, 158.0, 600.0, 182.0),
            text_line("合计", 60.0, 260.0, 120.0, 284.0),
            text_line("数量", 310.0, 110.0, 370.0, 134.0),
            text_line("数据线", 60.0, 210.0, 150.0, 234.0),
            text_line("7", 320.0, 260.0, 345.0, 284.0),
            text_line("2", 320.0, 161.0, 345.0, 185.0),
            text_line("150", 520.0, 210.0, 585.0, 234.0),
            text_line("费用明细表", 60.0, 40.0, 600.0, 74.0),
        ];

        sort_reading_order(&mut lines);
        let texts: Vec<&str> = lines.iter().map(|l| l.text.as_str()).collect();
        assert_eq!(
            texts,
            vec![
                "费用明细表",
                "项目",
                "数量",
                "金额",
                "扫描仪",
                "2",
                "1200",
                "数据线",
                "5",
                "150",
                "合计",
                "7",
                "1350",
            ]
        );
    }

    #[test]
    fn two_column_key_value_table_reads_row_by_row() {
        let mut lines = vec![
            text_line("2026-12-06", 260.0, 150.0, 420.0, 174.0),
            text_line("姓名", 60.0, 100.0, 130.0, 124.0),
            text_line("¥1,280.00", 260.0, 200.0, 410.0, 224.0),
            text_line("日期", 60.0, 152.0, 130.0, 176.0),
            text_line("张三", 260.0, 101.0, 330.0, 125.0),
            text_line("金额", 60.0, 199.0, 130.0, 223.0),
        ];

        sort_reading_order(&mut lines);
        let texts: Vec<&str> = lines.iter().map(|l| l.text.as_str()).collect();
        assert_eq!(
            texts,
            vec!["姓名", "张三", "日期", "2026-12-06", "金额", "¥1,280.00"]
        );
    }

    #[test]
    fn trailing_single_line_in_right_column_stays_after_left_column() {
        let mut lines = vec![
            text_line("R1 final trailing line", 540.0, 100.0, 940.0, 124.0),
            text_line("L2 left column line two", 60.0, 140.0, 460.0, 164.0),
            text_line("L1 left column line one", 60.0, 100.0, 460.0, 124.0),
            text_line("L3 left column line three", 60.0, 180.0, 460.0, 204.0),
        ];

        sort_reading_order(&mut lines);
        let texts: Vec<&str> = lines.iter().map(|l| l.text.as_str()).collect();
        assert_eq!(
            texts,
            vec![
                "L1 left column line one",
                "L2 left column line two",
                "L3 left column line three",
                "R1 final trailing line",
            ]
        );
    }
}
