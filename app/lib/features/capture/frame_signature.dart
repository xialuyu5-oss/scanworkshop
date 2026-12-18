import 'dart:typed_data';

import 'camera_device.dart';

/// Transient motion and print signatures. No preview buffer is retained or saved.
class FrameSignature {
  const FrameSignature._(this._tiles, this._detail, this.sharp);

  static const _columns = 32;
  static const _rows = 24;
  static const _width = _columns * 8;
  static const _height = _rows * 8;
  final Uint8List _tiles;
  final Int16List? _detail;

  /// Repeated dark strokes on light patches, not just a bright rectangle.
  bool get hasPrint => _detail != null;

  /// Local contrast at sensor resolution, not a claim that AF is locked.
  final bool sharp;

  /// Sample only at the analysis cadence, independent of camera resolution.
  static FrameSignature? sample(CameraLumaFrame frame) {
    if (!frame.hasVisiblePlane || frame.width < 96 || frame.height < 96) {
      return null;
    }
    final pixels = Uint8List(_width * _height);
    final cols = List.generate(
      _width,
      (x) => (2 * x + 1) * frame.width ~/ (2 * _width),
    );
    var edges = 0;
    final bytes = frame.luma, stride = frame.rowStride;
    for (var y = 0; y < _height; y++) {
      final row = (2 * y + 1) * frame.height ~/ (2 * _height);
      for (var x = 0; x < _width; x++) {
        final col = cols[x];
        final i = row * stride + col;
        final v = bytes[i];
        pixels[y * _width + x] = v;
        if ((col + 1 < frame.width && (bytes[i + 1] - v).abs() > 25) ||
            (row + 1 < frame.height && (bytes[i + stride] - v).abs() > 25)) {
          edges++;
        }
      }
    }

    final tiles = Uint8List(_columns * _rows);
    var light = 0, strokes = 0, printed = 0;
    for (var cell = 0; cell < tiles.length; cell++) {
      final left = cell % _columns * 8, top = cell ~/ _columns * 8;
      var sum = 0, paper = 0, marks = 0;
      for (var y = top; y < top + 8; y++) {
        for (var x = left; x < left + 8; x++) {
          final i = y * _width + x;
          final v = pixels[i];
          sum += v;
          if (v > 150) paper++;
          if (x == 0 || x == _width - 1 || y == 0 || y == _height - 1) {
            continue;
          }
          // A stroke has paper on both sides; a desk edge or shadow does not.
          final threshold = v < 90 ? 150 : v + 60;
          if ((pixels[i - 1] > threshold && pixels[i + 1] > threshold) ||
              (pixels[i - _width] > threshold &&
                  pixels[i + _width] > threshold)) {
            marks++;
          }
        }
      }
      tiles[cell] = (sum + 32) ~/ 64;
      light += paper;
      strokes += marks;
      if (paper >= 34 && marks >= 2) printed++;
    }
    final sharp = edges >= 32;
    final printedPage =
        sharp &&
        light >= pixels.length ~/ 6 &&
        printed >= 18 &&
        strokes >= 90 &&
        strokes < pixels.length ~/ 10;
    return FrameSignature._(
      tiles,
      printedPage ? _printDetail(frame) : null,
      sharp,
    );
  }

  static const _patchWidth = 20;
  static const _patchHeight = 16;
  static const _radius = 3;
  // Four by four patches, with room for a local shift and a two-cell difference.
  static const _stride = 4 * _patchWidth + 2 * _radius + 2;
  static const _lines = 4 * _patchHeight + 2 * _radius + 2;

  static Int16List _printDetail(CameraLumaFrame frame) {
    // Area sample the middle of the frame. Point sampling aliases fine strokes
    // into a different pattern even for a tiny displacement of the same page.
    const left = _width - 2 * _stride;
    const top = _height - 2 * _lines;
    final columns = List.generate(
      4 * _stride,
      (i) => (2 * (left + i) + 1) * frame.width ~/ (4 * _width),
    );
    final detail = Int16List(_stride * _lines);
    for (var y = 0; y < 4 * _lines; y++) {
      final row = (2 * (top + y) + 1) * frame.height ~/ (4 * _height);
      final start = row * frame.rowStride;
      final offset = (y ~/ 4) * _stride;
      for (var x = 0; x < columns.length; x++) {
        detail[offset + x ~/ 4] += frame.luma[start + columns[x]];
      }
    }
    // Mixed differences suppress broad side lighting and common line spacing,
    // but retain the ends of words and the corners of individual glyphs.
    for (var i = 0; i < detail.length - 2 * _stride - 2; i++) {
      detail[i] =
          (detail[i] -
              detail[i + 2] -
              detail[i + 2 * _stride] +
              detail[i + 2 * _stride + 2]) ~/
          16;
    }
    return detail;
  }

  static bool _samePatch(Int16List a, Int16List b, int start) {
    var aa = 0, bb = 0;
    for (var y = 0; y < _patchHeight; y++) {
      final row = start + y * _stride;
      for (var i = row; i < row + _patchWidth; i++) {
        aa += a[i] * a[i];
        bb += b[i] * b[i];
      }
    }
    // Blank or obscured patches do not vote for a new page.
    const minEnergy = _patchWidth * _patchHeight * 8 * 8;
    if (aa < minEnergy || bb < minEnergy) return true;
    // A slight zoom moves opposite corners in opposite directions. Look for
    // a local match, nearest first, instead of comparing fixed sensor tiles.
    const offsets = [0, -1, 1, -2, 2, -3, 3];
    for (final dy in offsets) {
      for (final dx in offsets) {
        final shift = dy * _stride + dx;
        var ab = 0;
        bb = 0;
        for (var y = 0; y < _patchHeight; y++) {
          final row = start + y * _stride;
          for (var i = row; i < row + _patchWidth; i++) {
            final v = b[i + shift];
            ab += a[i] * v;
            bb += v * v;
          }
        }
        // Normalised correlation 2*ab/(aa+bb) >= 1/3.
        if (6 * ab >= aa + bb) return true;
      }
    }
    return false;
  }

  bool _bodyChanged(FrameSignature other) {
    final a = _detail, b = other._detail;
    if (a == null || b == null) return false;
    var different = 0;
    for (var i = 0; i < 16; i++) {
      final row = _radius + (i ~/ 4) * _patchHeight;
      final col = _radius + (i % 4) * _patchWidth;
      if (!_samePatch(a, b, row * _stride + col)) different++;
      if (different > 8) return true;
      if (i + 1 - different >= 8) return false;
    }
    return false;
  }

  /// Use different thresholds for losing a steady hold and accepting a new
  /// page. Adjust for auto-exposure; ignore the rim for page identity so
  /// moving a finger or changing the background alone does not rearm.
  ({bool steady, bool newPage, bool moved}) compare(FrameSignature other) {
    // The median shift tracks exposure without spreading a local shadow over
    // the rest of the page as a change in the frame mean would do.
    final shifts = Uint16List(511);
    for (var i = 0; i < _tiles.length; i++) {
      shifts[_tiles[i] - other._tiles[i] + 255]++;
    }
    var rank = _tiles.length ~/ 2;
    var exposure = -255;
    while (rank >= shifts[exposure + 255]) {
      rank -= shifts[exposure + 255];
      exposure++;
    }
    var left = 0, right = 0, top = 0, bottom = 0;
    final motion = [0, 0, 0, 0];
    var difference = 0, large = 0, changed = 0;
    for (var i = 0; i < _tiles.length; i++) {
      final d = (_tiles[i] - other._tiles[i] - exposure).abs();
      difference += d;
      final x = i % _columns, y = i ~/ _columns;
      final region = (x < _columns ~/ 2 ? 0 : 1) + (y < _rows ~/ 2 ? 0 : 2);
      if (d > 32) {
        large++;
        motion[region]++;
      }
      if (x < 6 || x >= _columns - 6 || y < 5 || y >= _rows - 5) continue;
      if (d > 8) {
        if (x < 12) left++;
        if (x >= _columns - 12) right++;
        if (y < 9) top++;
        if (y >= _rows - 9) bottom++;
      }
      if (d > 12) {
        // On a sparsely printed page only count changes in local contrast.
        // A lamp can change the brightness of almost every tile on its own.
        final delta = _tiles[i] - other._tiles[i];
        final dx = _tiles[i + 1] - other._tiles[i + 1];
        final dy = _tiles[i + _columns] - other._tiles[i + _columns];
        if ((delta - dx).abs() > 16 || (delta - dy).abs() > 16) changed++;
      }
    }
    final steady = difference < _tiles.length * 8 && large < 40;
    // A fingertip can change several high-contrast tiles, and even move the
    // reported corners. Require evidence away from that one patch as well.
    final occluded = large < 24
        ? -1
        : motion.indexWhere((n) => n * 4 >= large * 3);
    final distributed = left >= 3 && right >= 3 && top >= 3 && bottom >= 3;
    final newPage =
        (distributed && occluded < 0 && changed >= 90) || _bodyChanged(other);
    return (
      steady: steady && !newPage,
      newPage: newPage,
      moved: !steady && distributed && occluded < 0,
    );
  }
}
