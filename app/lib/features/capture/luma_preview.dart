import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'camera_device.dart';

/// Distinguish a live but nearly black plane from a missing frame. Padding
/// bytes are not pixels. A healthy plane says nothing about the native texture.
bool isDarkPlane(CameraLumaFrame frame) {
  if (!frame.hasVisiblePlane) return true;
  final cols = math.min(frame.width, 16), rows = math.min(frame.height, 12);
  var lit = 0;
  for (var y = 0; y < rows; y++) {
    final row = ((2 * y + 1) * frame.height ~/ (2 * rows)) * frame.rowStride;
    for (var x = 0; x < cols; x++) {
      final col = (2 * x + 1) * frame.width ~/ (2 * cols);
      if (frame.luma[row + col] > 24 && ++lit * 50 > rows * cols) return false;
    }
  }
  return true;
}

/// A bounded greyscale view of the real analysis stream for devices whose
/// native preview texture is blank. Never used for the saved still image.
class LumaPreview extends ChangeNotifier {
  ui.Image? _image;
  ui.Image? get image => _image;
  int quarterTurns = 0;
  int _generation = 0;
  bool _decoding = false;
  DateTime? _lastFrame;

  /// Samples at most ten frames per second, keeping the native callback's
  /// borrowed bytes only long enough to copy a small display-sized frame.
  void offer(CameraLumaFrame frame, DateTime now) {
    final last = _lastFrame;
    if (_decoding ||
        (last != null &&
            now.difference(last) < const Duration(milliseconds: 100))) {
      return;
    }
    final w = frame.width, h = frame.height, stride = frame.rowStride;
    if (!frame.hasVisiblePlane) return;
    final step = (math.max(w, h) / 480).ceil();
    final width = (w + step - 1) ~/ step, height = (h + step - 1) ~/ step;
    final rgba = Uint32List(width * height);
    for (int y = 0, i = 0; y < h; y += step) {
      final row = y * stride;
      for (var x = 0; x < w; x += step) {
        rgba[i++] = 0xff000000 | (frame.luma[row + x] * 0x010101);
      }
    }
    _decoding = true;
    _lastFrame = now;
    final generation = _generation;
    ui.decodeImageFromPixels(
      rgba.buffer.asUint8List(),
      width,
      height,
      ui.PixelFormat.rgba8888,
      (next) {
        if (_generation != generation) {
          next.dispose();
          return;
        }
        _decoding = false;
        final previous = _image;
        _image = next;
        quarterTurns = (frame.sensorOrientation ~/ 90) % 4;
        notifyListeners();
        previous?.dispose();
      },
    );
  }

  /// Drops old frames, including a decode finishing after a session change.
  void clear() {
    _generation++;
    _decoding = false;
    _lastFrame = null;
    final previous = _image;
    _image = null;
    if (previous != null) {
      notifyListeners();
      previous.dispose();
    }
  }

  @override
  void dispose() {
    clear();
    super.dispose();
  }
}
