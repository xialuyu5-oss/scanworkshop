import 'dart:math' as math;
import 'dart:ui';

import '../../engine/page_draft.dart';
import '../../engine/scan_engine.dart';
import 'auto_capture_tracker.dart';
import 'quad_geometry.dart';

/// The automatic path needs stronger evidence than a user-drawn selection.
/// The native confidence is bounded by the least-supported fitted side.
ScanQuad? pageOutline(ScanDetection? detection) {
  if (detection == null ||
      !detection.confidence.isFinite ||
      detection.confidence < .65 ||
      detection.confidence > 1) {
    return null;
  }
  final q = detection.quad;
  if (!isValidCropQuad(
    q,
    minEdgeLength: .16,
    minArea: detection.confidence >= .9 ? .12 : .28,
    minSinAngle: .65,
  )) {
    return null;
  }
  final points = [q.tl, q.tr, q.br, q.bl];
  if (points.any((p) => p.x < .003 || p.x > .997 || p.y < .003 || p.y > .997)) {
    return null;
  }
  final edges = List.generate(4, (i) {
    final a = points[i], b = points[(i + 1) % 4];
    return Offset(a.x - b.x, a.y - b.y).distance;
  });
  for (var i = 0; i < 4; i++) {
    if (edges[i] > 1.65 * edges[(i + 2) % 4]) return null;
  }
  return q;
}

/// Flags perspective estimates that need a paper ratio or explicit review.
bool hasAmbiguousAspect(ScanQuad q) {
  // Dividing the cross products by area cancels image scaling and rotation.
  final area = quadArea(q);
  if (!area.isFinite || area <= 0) return true;
  double taper(ScanPoint a, ScanPoint b, ScanPoint c, ScanPoint d) =>
      ((b.x - a.x) * (c.y - d.y) - (b.y - a.y) * (c.x - d.x)).abs() / area;
  final x = taper(q.tl, q.tr, q.br, q.bl);
  final y = taper(q.tr, q.br, q.bl, q.tl);
  final minor = math.min(x, y), major = math.max(x, y);
  // Slight yaw does not make a nearly single-axis tilt well constrained.
  if (minor < .06 && major > .08 && major > 2 * minor) return true;

  // The diagonals meet at the projected page centre. A displaced, tapered
  // page is sensitive to the renderer's centred-camera assumption. Use the
  // offset in page widths as a review heuristic, never as camera calibration.
  final t = taper(q.tl, q.tr, q.bl, q.tr) / 2;
  final offset = Offset(
    q.tl.x + t * (q.br.x - q.tl.x) - .5,
    q.tl.y + t * (q.br.y - q.tl.y) - .5,
  );
  return major * offset.distance > .02 * math.sqrt(area);
}

final _activeFits = Set<ScanEngine>.identity();

// The caller can time out, but the native decoder still owns its memory.
// Release the slot on actual completion, including a late error.
Future<ScanDetection?> _fitStill(ScanEngine engine, String path) async {
  if (!_activeFits.add(engine)) return null;
  try {
    return await engine.detectDocument(path);
  } finally {
    _activeFits.remove(engine);
  }
}

/// Refit on the complete EXIF-oriented still, never on a preview screenshot.
/// A preview can veto a much smaller crop but cannot supply missing coordinates.
Future<PageDraft> draftFromStill(
  ScanEngine engine,
  String path,
  ScanFilter filter, {
  ScanQuad? preview,
  bool conflictingEdges = false,
  bool allowEarlyMatch = false,
}) async {
  final full = PageDraft(
    sourcePath: path,
    filter: filter,
    cropReview: CropReview.fullImage,
  );
  ScanDetection? detection;
  try {
    // A late edge fit must not hold the shutter or an import batch hostage.
    detection = await _fitStill(
      engine,
      path,
    ).timeout(const Duration(seconds: 4));
  } catch (_) {
    return full;
  }
  final q = pageOutline(detection);
  if (q == null || (preview != null && quadArea(q) < .75 * quadArea(preview))) {
    return full;
  }

  final inferred = detection!.confidence < .88;
  if (conflictingEdges &&
      (!allowEarlyMatch ||
          inferred ||
          preview == null ||
          AutoCaptureTracker.maxCornerDriftFraction(q, preview) >= .02)) {
    return full;
  }
  var crop = q;
  if (inferred) {
    // Leave a rim around the intersections of partially visible sides. Don't
    // clamp a projected corner into the image and invent a new perspective.
    final cx = (q.tl.x + q.tr.x + q.br.x + q.bl.x) / 4;
    final cy = (q.tl.y + q.tr.y + q.br.y + q.bl.y) / 4;
    ScanPoint extend(ScanPoint p) =>
        ScanPoint(x: p.x + .02 * (p.x - cx), y: p.y + .02 * (p.y - cy));
    crop = ScanQuad(
      tl: extend(q.tl),
      tr: extend(q.tr),
      br: extend(q.br),
      bl: extend(q.bl),
    );
    if (!isValidCropQuad(crop)) return full;
  }
  if (hasAmbiguousAspect(crop)) {
    return PageDraft(
      sourcePath: path,
      filter: filter,
      cropReview: CropReview.fullImage,
      suggestedCrop: crop,
    );
  }
  return PageDraft(
    sourcePath: path,
    filter: filter,
    quad: crop,
    cropReview: inferred ? CropReview.inferred : CropReview.automatic,
  );
}
