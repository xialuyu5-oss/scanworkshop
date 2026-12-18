import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:scanworkshop/engine/scan_engine.dart';
import 'package:scanworkshop/features/capture/auto_capture_tracker.dart';
import 'package:scanworkshop/features/capture/camera_device.dart';
import 'package:scanworkshop/features/capture/frame_signature.dart';
import 'package:scanworkshop/features/capture/luma_preview.dart';

CameraLumaFrame _page({
  int offset = 0,
  int exposure = 0,
  bool blank = false,
  bool second = false,
  bool noise = false,
  int padding = 0,
}) {
  const width = 256, height = 192, stride = 288;
  final random = math.Random(7);
  final bytes = Uint8List(stride * (height - 1) + width);
  for (var y = 0; y < height; y++) {
    final start = y * stride;
    for (var x = 0; x < width; x++) {
      final line = (y - offset) % (second ? 13 : 9) == 0;
      final printed = x > 36 && x < (second ? 160 : 215) && y > 28 && y < 165;
      bytes[start + x] = noise
          ? random.nextInt(256)
          : (!blank && printed && line ? 38 : 222) + exposure;
    }
    if (y != height - 1) {
      bytes.fillRange(start + width, start + stride, padding);
    }
  }
  return CameraLumaFrame(
    luma: bytes,
    width: width,
    height: height,
    rowStride: stride,
    sensorOrientation: 90,
  );
}

// Two pages with the same margins, line spacing, heading and page number.
// Only gaps between words in the body change.
CameraLumaFrame _book(int page, {double scale = 1, int light = 0}) {
  const width = 960, height = 540;
  final words = math.Random(page);
  final pixels = Uint8List(width * height)..fillRange(0, width * height, 68);
  void bar(int x, int y, int w, int h, int shade) {
    for (var row = y; row < y + h; row++) {
      final start = row * width + x;
      pixels.fillRange(start, start + w, shade);
    }
  }

  bar(173, 55, 614, 430, 225);
  bar(213, 90, 14, 118, 72);
  bar(738, 265, 9, 6, 60);
  for (var line = 0; line < 24; line++) {
    for (var y = 90; y < 437;) {
      final length = 7 + words.nextInt(36);
      bar(262 + line * 17, y, 4, math.min(450 - y, length), 60);
      y += length + 4 + words.nextInt(6);
    }
  }
  final bytes = Uint8List(pixels.length);
  for (var y = 0; y < height; y++) {
    final row = (270 + (y - 270) / scale).round();
    for (var x = 0; x < width; x++) {
      final col = (480 + (x - 480) / scale).round();
      final shade =
          pixels[row * width + col] + (light * (x - 480) / 480).floor();
      bytes[y * width + x] = shade.clamp(0, 255);
    }
  }
  return CameraLumaFrame(
    luma: bytes,
    width: width,
    height: height,
    rowStride: width,
    sensorOrientation: 90,
  );
}

void main() {
  final first = FrameSignature.sample(_page())!;
  final second = FrameSignature.sample(_page(second: true))!;
  final blank = FrameSignature.sample(_page(blank: true))!;
  final start = DateTime.utc(2026);
  DateTime time(int i) => start.add(Duration(milliseconds: 200 * i));
  const edge = ScanDetection(quad: fullQuad, confidence: .9);

  test('ignores padding, rejects malformed, empty and noisy scenes', () {
    expect(first.hasPrint, isTrue);
    expect(blank.hasPrint, isFalse);
    expect(FrameSignature.sample(_page(noise: true))!.hasPrint, isFalse);
    expect(
      FrameSignature.sample(_page(padding: 255))!.compare(first).steady,
      isTrue,
    );
    final malformed = CameraLumaFrame(
      luma: Uint8List(256 * 192),
      width: 256,
      height: 192,
      rowStride: 257,
      sensorOrientation: 0,
    );
    expect(FrameSignature.sample(malformed), isNull);
    expect(isDarkPlane(malformed), isTrue);
    final tracker = AutoCaptureTracker();
    for (var i = 0; i < 20; i++) {
      expect(
        tracker.update(null, time(i), frame: blank).shouldCapture,
        isFalse,
      );
    }
  });

  test('holds on print without trusting missing or jumping edges', () {
    for (final hasEdges in [true, false]) {
      final tracker = AutoCaptureTracker();
      final fires = <int>[];
      for (var i = 0; i < 24; i++) {
        final detection = hasEdges && i.isEven ? edge : null;
        final update = tracker.update(detection, time(i), frame: first);
        expect(tracker.outline, isNull);
        if (update.shouldCapture) {
          expect(tracker.conflictingEdges, isTrue);
          fires.add(i);
        }
      }
      expect(fires, [7]);
    }
  });

  test(
    'a same-position page turn re-arms but flicker and brief motion do not',
    () {
      final tracker = AutoCaptureTracker();
      final brighter = FrameSignature.sample(_page(exposure: 18))!;
      final fires = <int>[];
      for (var i = 0; i < 34; i++) {
        final frame = i >= 20 || i == 8 ? second : (i.isOdd ? first : brighter);
        final update = tracker.update(
          i >= 9 && i < 16 ? null : edge,
          time(i),
          frame: frame,
        );
        if (update.shouldCapture) {
          expect(tracker.conflictingEdges, isFalse);
          fires.add(i);
          tracker.interrupt();
        }
      }
      expect(fires, [5, 25]);
    },
  );

  test('stale or moving content cannot complete an old hold', () {
    final tracker = AutoCaptureTracker();
    tracker.update(edge, time(0), frame: first);
    expect(tracker.update(edge, time(10), frame: first).shouldCapture, isFalse);
    for (var i = 11; i < 23; i++) {
      final update = tracker.update(
        edge,
        time(i),
        frame: i.isEven ? first : second,
      );
      expect(update.shouldCapture, isFalse);
    }
  });

  for (final edges in [true, false]) {
    List<int> sequence(CameraLumaFrame next, {double scale = 1}) {
      final tracker = AutoCaptureTracker();
      final page = FrameSignature.sample(_book(1))!;
      final changed = FrameSignature.sample(next)!;
      final frames = [for (var i = 0; i < 4; i++) _book(1)];
      for (var i = 0; i < frames.length; i++) {
        for (var row = 340; row < 420; row++) {
          final start = row * 960 + 550 + 12 * i;
          frames[i].luma.fillRange(start, start + 110, 112);
        }
      }
      final hand = frames.map((f) => FrameSignature.sample(f)!).toList();
      final fires = <int>[];
      for (var i = 0; i < 34; i++) {
        final frame = i < 10 ? page : (i < 14 ? hand[i - 10] : changed);
        final dx = .4 * (i < 14 ? 1 : scale);
        final dy = .32 * (i < 14 ? 1 : scale);
        final quad = ScanQuad(
          tl: ScanPoint(x: .5 - dx, y: .5 - dy),
          tr: ScanPoint(x: .5 + dx, y: .5 - dy),
          br: ScanPoint(x: .5 + dx, y: .5 + dy),
          bl: ScanPoint(x: .5 - dx, y: .5 + dy),
        );
        final detection = edges
            ? ScanDetection(quad: quad, confidence: 1)
            : null;
        if (tracker.update(detection, time(i), frame: frame).shouldCapture) {
          fires.add(i);
          tracker.interrupt();
        }
      }
      return fires;
    }

    test('only body text changes during a turn (edges: $edges)', () {
      expect(sequence(_book(2)), edges ? [5, 19] : [7, 21]);
    });
    test('moving closer to the same page is not a turn (edges: $edges)', () {
      expect(sequence(_book(1, scale: 1.05), scale: 1.05), edges ? [5] : [7]);
    });
    test('a lamp brightening one side is not a turn (edges: $edges)', () {
      for (final light in [30, 45]) {
        expect(sequence(_book(1, light: light)), edges ? [5] : [7]);
      }
    });
  }

  test('a fingertip resting on the same print is not a new page', () {
    for (final (left, top, size) in [
      (64, 80, 16),
      (96, 64, 64),
      (12, 96, 80),
    ]) {
      final covered = _page();
      for (var y = top; y < top + size; y++) {
        final start = y * covered.rowStride + left;
        covered.luma.fillRange(start, start + size, 115);
      }
      final thumb = FrameSignature.sample(covered)!;
      final tracker = AutoCaptureTracker();
      final fires = <int>[];
      for (var i = 0; i < 32; i++) {
        final frame = i >= 9 && i < 20 ? thumb : first;
        if (tracker.update(edge, time(i), frame: frame).shouldCapture) {
          fires.add(i);
          tracker.interrupt();
        }
      }
      expect(fires, [5], reason: 'covered area $size x $size');
    }
  });

  test('manual capture without edges remembers print until a real absence', () {
    final tracker = AutoCaptureTracker();
    tracker.update(null, start, frame: first, automatic: false);
    tracker.markCaptured(null);
    tracker.interrupt();
    final fires = <int>[];
    for (var i = 1; i <= 23; i++) {
      final update = tracker.update(
        null,
        time(i),
        frame: i == 9 || i == 10 ? blank : first,
      );
      if (update.shouldCapture) fires.add(i);
    }
    expect(fires, [18]);
  });
}
