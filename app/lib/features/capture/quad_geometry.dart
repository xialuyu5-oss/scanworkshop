import 'dart:math' as math;
import 'dart:ui';

import '../../engine/scan_engine.dart';

/// Interactive handles on the crop quad: four corners and four edges.
enum CropHandle {
  tl,
  tr,
  br,
  bl,
  top,
  right,
  bottom,
  left,
}

/// Normalises any rotation angle to one of `0`, `90`, `180`, or `270` degrees.
int normaliseQuarterRotation(int rotationDegrees) {
  final mod = ((rotationDegrees % 360) + 360) % 360;
  return ((mod + 45) ~/ 90 * 90) % 360;
}

/// Maps a normalised sensor-space point (`0..1`) to upright preview space
/// after rotating clockwise by [rotationDegrees] (`0`, `90`, `180`, `270`).
ScanPoint mapSensorPointToUpright(ScanPoint point, int rotationDegrees) {
  return switch (normaliseQuarterRotation(rotationDegrees)) {
    0 => point,
    90 => ScanPoint(x: 1.0 - point.y, y: point.x),
    180 => ScanPoint(x: 1.0 - point.x, y: 1.0 - point.y),
    270 => ScanPoint(x: point.y, y: 1.0 - point.x),
    _ => point,
  };
}

/// Maps a normalised sensor-space quad to upright preview space, preserving the
/// `tl, tr, br, bl` corner roles in upright coordinates.
ScanQuad mapSensorQuadToUpright(ScanQuad quad, int rotationDegrees) {
  final rot = normaliseQuarterRotation(rotationDegrees);
  final tl = mapSensorPointToUpright(quad.tl, rot);
  final tr = mapSensorPointToUpright(quad.tr, rot);
  final br = mapSensorPointToUpright(quad.br, rot);
  final bl = mapSensorPointToUpright(quad.bl, rot);

  return switch (rot) {
    0 => ScanQuad(tl: tl, tr: tr, br: br, bl: bl),
    90 => ScanQuad(tl: bl, tr: tl, br: tr, bl: br),
    180 => ScanQuad(tl: br, tr: bl, br: tl, bl: tr),
    270 => ScanQuad(tl: tr, tr: br, br: bl, bl: tl),
    _ => ScanQuad(tl: tl, tr: tr, br: br, bl: bl),
  };
}

/// Returns the upright display dimensions for a sensor preview of [sensorSize]
/// rotated clockwise by [rotationDegrees].
Size uprightPreviewSize(Size sensorSize, int rotationDegrees) {
  final rot = normaliseQuarterRotation(rotationDegrees);
  if (rot == 90 || rot == 270) {
    return Size(sensorSize.height, sensorSize.width);
  }
  return sensorSize;
}

/// Maps a normalised upright preview point (`0..1`) into widget coordinates
/// when content of size [contentSize] is displayed with centered `BoxFit.cover`
/// inside a box of size [widgetSize].
Offset mapUprightPointToCoverWidget(
  ScanPoint point, {
  required Size contentSize,
  required Size widgetSize,
}) {
  if (contentSize.width <= 0 ||
      contentSize.height <= 0 ||
      widgetSize.width <= 0 ||
      widgetSize.height <= 0) {
    return Offset.zero;
  }
  final scale = math.max(
    widgetSize.width / contentSize.width,
    widgetSize.height / contentSize.height,
  );
  final scaledWidth = contentSize.width * scale;
  final scaledHeight = contentSize.height * scale;
  final offsetX = (widgetSize.width - scaledWidth) / 2.0;
  final offsetY = (widgetSize.height - scaledHeight) / 2.0;

  return Offset(
    offsetX + point.x * scaledWidth,
    offsetY + point.y * scaledHeight,
  );
}

/// Maps all four corners of an upright normalised quad to widget coordinates
/// under centered `BoxFit.cover`.
List<Offset> mapUprightQuadToCoverWidget(
  ScanQuad quad, {
  required Size contentSize,
  required Size widgetSize,
}) =>
    <Offset>[
      mapUprightPointToCoverWidget(
        quad.tl,
        contentSize: contentSize,
        widgetSize: widgetSize,
      ),
      mapUprightPointToCoverWidget(
        quad.tr,
        contentSize: contentSize,
        widgetSize: widgetSize,
      ),
      mapUprightPointToCoverWidget(
        quad.br,
        contentSize: contentSize,
        widgetSize: widgetSize,
      ),
      mapUprightPointToCoverWidget(
        quad.bl,
        contentSize: contentSize,
        widgetSize: widgetSize,
      ),
    ];

/// Computes the centered `BoxFit.contain` rectangle for [imageSize] inside
/// [bounds].
Rect computeFittedImageRect({
  required Size imageSize,
  required Rect bounds,
}) {
  if (imageSize.width <= 0 ||
      imageSize.height <= 0 ||
      bounds.width <= 0 ||
      bounds.height <= 0) {
    return bounds;
  }
  final scale = math.min(
    bounds.width / imageSize.width,
    bounds.height / imageSize.height,
  );
  final drawWidth = imageSize.width * scale;
  final drawHeight = imageSize.height * scale;
  final left = bounds.left + (bounds.width - drawWidth) / 2.0;
  final top = bounds.top + (bounds.height - drawHeight) / 2.0;
  return Rect.fromLTWH(left, top, drawWidth, drawHeight);
}

/// Converts a normalised image coordinate (`0..1`) to widget coordinates inside
/// [imageRect].
Offset normalisedToWidget(ScanPoint point, Rect imageRect) => Offset(
      imageRect.left + point.x * imageRect.width,
      imageRect.top + point.y * imageRect.height,
    );

/// Converts a widget coordinate to normalised image coordinates relative to
/// [imageRect].
ScanPoint widgetToNormalised(Offset position, Rect imageRect) {
  if (imageRect.width <= 0 || imageRect.height <= 0) {
    return const ScanPoint(x: 0, y: 0);
  }
  return ScanPoint(
    x: (position.dx - imageRect.left) / imageRect.width,
    y: (position.dy - imageRect.top) / imageRect.height,
  );
}

/// Returns the normalised position of [handle] on [quad] (either a corner or
/// the midpoint of an edge).
ScanPoint cropHandlePosition(ScanQuad quad, CropHandle handle) {
  return switch (handle) {
    CropHandle.tl => quad.tl,
    CropHandle.tr => quad.tr,
    CropHandle.br => quad.br,
    CropHandle.bl => quad.bl,
    CropHandle.top => _midpoint(quad.tl, quad.tr),
    CropHandle.right => _midpoint(quad.tr, quad.br),
    CropHandle.bottom => _midpoint(quad.br, quad.bl),
    CropHandle.left => _midpoint(quad.bl, quad.tl),
  };
}

/// Clamps every corner of [quad] into `[0.0, 1.0]`.
ScanQuad clampQuad(ScanQuad quad) => ScanQuad(
      tl: _clampPoint(quad.tl),
      tr: _clampPoint(quad.tr),
      br: _clampPoint(quad.br),
      bl: _clampPoint(quad.bl),
    );

/// Unsigned polygon area of [quad] in normalised image units (`0..1`).
double quadArea(ScanQuad quad) {
  final pts = [quad.tl, quad.tr, quad.br, quad.bl];
  var sum = 0.0;
  for (var i = 0; i < 4; i++) {
    final a = pts[i];
    final b = pts[(i + 1) % 4];
    sum += a.x * b.y - b.x * a.y;
  }
  return sum.abs() * 0.5;
}

/// Checks whether [quad] lies inside `[0, 1]^2`, is strictly convex in screen
/// clockwise order, and meets the minimum edge length, angle, and area bounds.
bool isValidCropQuad(
  ScanQuad quad, {
  double minEdgeLength = 0.08,
  double minArea = 0.01,
  double minSinAngle = 0.12,
}) {
  final pts = [quad.tl, quad.tr, quad.br, quad.bl];
  const eps = 1e-9;

  for (final p in pts) {
    if (!p.x.isFinite || !p.y.isFinite) return false;
    if (p.x < -eps || p.x > 1.0 + eps || p.y < -eps || p.y > 1.0 + eps) {
      return false;
    }
  }

  final edges = List<Offset>.generate(4, (i) {
    final a = pts[i];
    final b = pts[(i + 1) % 4];
    return Offset(b.x - a.x, b.y - a.y);
  });

  final lengths = List<double>.generate(4, (i) => edges[i].distance);
  for (final len in lengths) {
    if (len < minEdgeLength - eps) return false;
  }

  for (var i = 0; i < 4; i++) {
    final e1 = edges[i];
    final e2 = edges[(i + 1) % 4];
    final cross = e1.dx * e2.dy - e1.dy * e2.dx;
    if (cross <= 0) return false;
    final sinAngle = cross / (lengths[i] * lengths[(i + 1) % 4]);
    if (sinAngle < minSinAngle) return false;
  }

  if (quadArea(quad) < minArea - eps) return false;
  return true;
}

/// Moves a corner or edge [handle] of [quad] by [normalisedDelta] while
/// keeping all corners inside `[0, 1]^2`, strictly convex, and above minimum
/// size.
ScanQuad moveCropHandle(
  ScanQuad quad,
  CropHandle handle,
  Offset normalisedDelta, {
  double minEdgeLength = 0.08,
  double minArea = 0.01,
  double minSinAngle = 0.12,
}) {
  if (normalisedDelta == Offset.zero) return quad;

  bool valid(ScanQuad candidate) => isValidCropQuad(
        candidate,
        minEdgeLength: minEdgeLength,
        minArea: minArea,
        minSinAngle: minSinAngle,
      );

  final target = _applyDeltaClamped(quad, handle, normalisedDelta);
  if (valid(target)) return target;

  // If the starting quad itself is somehow invalid, fall back safely.
  if (!valid(quad)) {
    final clamped = clampQuad(quad);
    return valid(clamped) ? clamped : fullQuad;
  }

  final direct = _binarySearchValid(quad, target, valid);

  // Allow sliding along X or Y independently when a diagonal drag hits a limit.
  final xOnlyTarget = _replaceMovedComponents(
    base: direct,
    from: target,
    handle: handle,
    takeX: true,
    takeY: false,
  );
  final yOnlyTarget = _replaceMovedComponents(
    base: direct,
    from: target,
    handle: handle,
    takeX: false,
    takeY: true,
  );

  final slideX = _binarySearchValid(direct, xOnlyTarget, valid);
  final slideY = _binarySearchValid(direct, yOnlyTarget, valid);

  final candidates = [direct, slideX, slideY];
  var best = direct;
  var bestDist = _quadDistanceSq(direct, target);
  for (final candidate in candidates.skip(1)) {
    final dist = _quadDistanceSq(candidate, target);
    if (dist < bestDist) {
      bestDist = dist;
      best = candidate;
    }
  }
  return best;
}

/// Advances [rotation] by 90 degrees clockwise.
ScanRotation rotateClockwise(ScanRotation rotation) {
  return switch (rotation) {
    ScanRotation.deg0 => ScanRotation.deg90,
    ScanRotation.deg90 => ScanRotation.deg180,
    ScanRotation.deg180 => ScanRotation.deg270,
    ScanRotation.deg270 => ScanRotation.deg0,
  };
}

ScanPoint _midpoint(ScanPoint a, ScanPoint b) => ScanPoint(
      x: (a.x + b.x) * 0.5,
      y: (a.y + b.y) * 0.5,
    );

ScanPoint _clampPoint(ScanPoint p) => ScanPoint(
      x: p.x.clamp(0.0, 1.0),
      y: p.y.clamp(0.0, 1.0),
    );

ScanPoint _shiftClamped(ScanPoint p, Offset delta) => ScanPoint(
      x: (p.x + delta.dx).clamp(0.0, 1.0),
      y: (p.y + delta.dy).clamp(0.0, 1.0),
    );

ScanQuad _applyDeltaClamped(ScanQuad quad, CropHandle handle, Offset delta) {
  return switch (handle) {
    CropHandle.tl => ScanQuad(
        tl: _shiftClamped(quad.tl, delta),
        tr: quad.tr,
        br: quad.br,
        bl: quad.bl,
      ),
    CropHandle.tr => ScanQuad(
        tl: quad.tl,
        tr: _shiftClamped(quad.tr, delta),
        br: quad.br,
        bl: quad.bl,
      ),
    CropHandle.br => ScanQuad(
        tl: quad.tl,
        tr: quad.tr,
        br: _shiftClamped(quad.br, delta),
        bl: quad.bl,
      ),
    CropHandle.bl => ScanQuad(
        tl: quad.tl,
        tr: quad.tr,
        br: quad.br,
        bl: _shiftClamped(quad.bl, delta),
      ),
    CropHandle.top => ScanQuad(
        tl: _shiftClamped(quad.tl, delta),
        tr: _shiftClamped(quad.tr, delta),
        br: quad.br,
        bl: quad.bl,
      ),
    CropHandle.right => ScanQuad(
        tl: quad.tl,
        tr: _shiftClamped(quad.tr, delta),
        br: _shiftClamped(quad.br, delta),
        bl: quad.bl,
      ),
    CropHandle.bottom => ScanQuad(
        tl: quad.tl,
        tr: quad.tr,
        br: _shiftClamped(quad.br, delta),
        bl: _shiftClamped(quad.bl, delta),
      ),
    CropHandle.left => ScanQuad(
        tl: _shiftClamped(quad.tl, delta),
        tr: quad.tr,
        br: quad.br,
        bl: _shiftClamped(quad.bl, delta),
      ),
  };
}

ScanQuad _replaceMovedComponents({
  required ScanQuad base,
  required ScanQuad from,
  required CropHandle handle,
  required bool takeX,
  required bool takeY,
}) {
  ScanPoint pick(ScanPoint b, ScanPoint f) => ScanPoint(
        x: takeX ? f.x : b.x,
        y: takeY ? f.y : b.y,
      );

  return switch (handle) {
    CropHandle.tl => ScanQuad(
        tl: pick(base.tl, from.tl),
        tr: base.tr,
        br: base.br,
        bl: base.bl,
      ),
    CropHandle.tr => ScanQuad(
        tl: base.tl,
        tr: pick(base.tr, from.tr),
        br: base.br,
        bl: base.bl,
      ),
    CropHandle.br => ScanQuad(
        tl: base.tl,
        tr: base.tr,
        br: pick(base.br, from.br),
        bl: base.bl,
      ),
    CropHandle.bl => ScanQuad(
        tl: base.tl,
        tr: base.tr,
        br: base.br,
        bl: pick(base.bl, from.bl),
      ),
    CropHandle.top => ScanQuad(
        tl: pick(base.tl, from.tl),
        tr: pick(base.tr, from.tr),
        br: base.br,
        bl: base.bl,
      ),
    CropHandle.right => ScanQuad(
        tl: base.tl,
        tr: pick(base.tr, from.tr),
        br: pick(base.br, from.br),
        bl: base.bl,
      ),
    CropHandle.bottom => ScanQuad(
        tl: base.tl,
        tr: base.tr,
        br: pick(base.br, from.br),
        bl: pick(base.bl, from.bl),
      ),
    CropHandle.left => ScanQuad(
        tl: pick(base.tl, from.tl),
        tr: base.tr,
        br: base.br,
        bl: pick(base.bl, from.bl),
      ),
  };
}

ScanQuad _lerpQuad(ScanQuad a, ScanQuad b, double t) => ScanQuad(
      tl: _lerpPoint(a.tl, b.tl, t),
      tr: _lerpPoint(a.tr, b.tr, t),
      br: _lerpPoint(a.br, b.br, t),
      bl: _lerpPoint(a.bl, b.bl, t),
    );

ScanPoint _lerpPoint(ScanPoint a, ScanPoint b, double t) => ScanPoint(
      x: a.x + (b.x - a.x) * t,
      y: a.y + (b.y - a.y) * t,
    );

ScanQuad _binarySearchValid(
  ScanQuad validStart,
  ScanQuad target,
  bool Function(ScanQuad) isValid,
) {
  if (isValid(target)) return target;
  var low = 0.0;
  var high = 1.0;
  var best = validStart;
  for (var i = 0; i < 14; i++) {
    final mid = (low + high) * 0.5;
    final candidate = _lerpQuad(validStart, target, mid);
    if (isValid(candidate)) {
      low = mid;
      best = candidate;
    } else {
      high = mid;
    }
  }
  return best;
}

double _quadDistanceSq(ScanQuad a, ScanQuad b) =>
    _pointDistSq(a.tl, b.tl) +
    _pointDistSq(a.tr, b.tr) +
    _pointDistSq(a.br, b.br) +
    _pointDistSq(a.bl, b.bl);

double _pointDistSq(ScanPoint a, ScanPoint b) {
  final dx = a.x - b.x;
  final dy = a.y - b.y;
  return dx * dx + dy * dy;
}
