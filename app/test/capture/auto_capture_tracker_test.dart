import 'package:flutter_test/flutter_test.dart';
import 'package:scanworkshop/engine/scan_engine.dart';
import 'package:scanworkshop/features/capture/auto_capture_tracker.dart';

void main() {
  test('rearms if the next sheet returns after the absence window at the same position', () {
    final tracker = AutoCaptureTracker();
    final start = DateTime(2026, 12, 9);
    final detection = ScanDetection(quad: fullQuad, confidence: 1);
    tracker.markCaptured(fullQuad);
    tracker.update(null, start);
    final returned = start.add(const Duration(milliseconds: 340));
    expect(
      tracker.update(detection, returned).status,
      AutoCaptureStatus.holding,
    );
    expect(
      tracker
          .update(detection, returned.add(tracker.holdDuration))
          .shouldCapture,
      isTrue,
    );
    expect(
      tracker
          .update(detection, returned.add(const Duration(seconds: 3)))
          .shouldCapture,
      isFalse,
    );
  });

  const baseQuad = ScanQuad(
    tl: ScanPoint(x: 0.15, y: 0.15),
    tr: ScanPoint(x: 0.85, y: 0.15),
    br: ScanPoint(x: 0.85, y: 0.85),
    bl: ScanPoint(x: 0.15, y: 0.85),
  );

  test(
    'manual shutter before detection does not auto-capture the same sheet',
    () {
      final tracker = AutoCaptureTracker()..markCaptured(null);
      final now = DateTime(2026, 12, 10);
      const page = ScanDetection(quad: baseQuad, confidence: .9);
      expect(tracker.update(page, now).status, AutoCaptureStatus.cooldown);
      expect(
        tracker.update(page, now.add(const Duration(seconds: 3))).shouldCapture,
        isFalse,
      );
    },
  );

  ScanQuad shiftQuad(ScanQuad q, double dx, double dy) => ScanQuad(
    tl: ScanPoint(x: q.tl.x + dx, y: q.tl.y + dy),
    tr: ScanPoint(x: q.tr.x + dx, y: q.tr.y + dy),
    br: ScanPoint(x: q.br.x + dx, y: q.br.y + dy),
    bl: ScanPoint(x: q.bl.x + dx, y: q.bl.y + dy),
  );

  group('AutoCaptureTracker', () {
    test(
      'fires once when stable for one second and does not double-capture',
      () {
        final tracker = AutoCaptureTracker();
        final t0 = DateTime(2026, 12, 5, 12, 0, 0);

        final u0 = tracker.update(
          const ScanDetection(quad: baseQuad, confidence: 0.85),
          t0,
        );
        expect(u0.shouldCapture, isFalse);
        expect(u0.status, AutoCaptureStatus.holding);

        // Slight jitter (< 2% of diagonal ~ 0.0282) at 500 ms.
        final u1 = tracker.update(
          ScanDetection(
            quad: shiftQuad(baseQuad, 0.005, 0.005),
            confidence: 0.9,
          ),
          t0.add(const Duration(milliseconds: 500)),
        );
        expect(u1.shouldCapture, isFalse);
        expect(u1.status, AutoCaptureStatus.holding);
        expect(u1.progress, closeTo(0.5, 1e-6));

        // Stable past 1000 ms -> fires once.
        final u2 = tracker.update(
          ScanDetection(
            quad: shiftQuad(baseQuad, 0.006, 0.004),
            confidence: 0.9,
          ),
          t0.add(const Duration(milliseconds: 1050)),
        );
        expect(u2.shouldCapture, isTrue);
        expect(u2.status, AutoCaptureStatus.triggered);

        // Keeping the same sheet under the camera never triggers again.
        for (var i = 1; i <= 10; i++) {
          final uNext = tracker.update(
            const ScanDetection(quad: baseQuad, confidence: 0.95),
            t0.add(Duration(milliseconds: 1050 + i * 250)),
          );
          expect(uNext.shouldCapture, isFalse);
          expect(uNext.status, AutoCaptureStatus.cooldown);
        }
      },
    );

    test('never fires when corners keep moving more than 2% of diagonal', () {
      final tracker = AutoCaptureTracker();
      final t0 = DateTime(2026, 12, 5, 12, 0, 0);

      // Move by 0.04 along X every 300ms (0.04 / sqrt(2) ~= 2.83% > 2%).
      for (var i = 0; i < 12; i++) {
        final offset = (i % 2 == 0) ? 0.0 : 0.04;
        final u = tracker.update(
          ScanDetection(quad: shiftQuad(baseQuad, offset, 0), confidence: 0.9),
          t0.add(Duration(milliseconds: i * 300)),
        );
        expect(u.shouldCapture, isFalse);
      }
    });

    test('never fires when confidence is below 0.6', () {
      final tracker = AutoCaptureTracker();
      final t0 = DateTime(2026, 12, 5, 12, 0, 0);

      for (var i = 0; i < 10; i++) {
        final u = tracker.update(
          const ScanDetection(quad: baseQuad, confidence: 0.59),
          t0.add(Duration(milliseconds: i * 250)),
        );
        expect(u.shouldCapture, isFalse);
        expect(u.status, AutoCaptureStatus.searching);
      }
    });

    test('re-arms and fires again after page leaves and returns', () {
      final tracker = AutoCaptureTracker();
      final t0 = DateTime(2026, 12, 5, 12, 0, 0);

      // First capture.
      tracker.update(const ScanDetection(quad: baseQuad, confidence: 0.8), t0);
      final first = tracker.update(
        const ScanDetection(quad: baseQuad, confidence: 0.8),
        t0.add(const Duration(milliseconds: 1000)),
      );
      expect(first.shouldCapture, isTrue);

      // Page leaves for >= 300 ms.
      tracker.update(null, t0.add(const Duration(milliseconds: 1200)));
      tracker.update(null, t0.add(const Duration(milliseconds: 1550)));

      // New page arrives and holds still for 1 second.
      final returnStart = t0.add(const Duration(milliseconds: 1800));
      final holdStart = tracker.update(
        const ScanDetection(quad: baseQuad, confidence: 0.85),
        returnStart,
      );
      expect(holdStart.shouldCapture, isFalse);
      expect(holdStart.status, AutoCaptureStatus.holding);

      final second = tracker.update(
        const ScanDetection(quad: baseQuad, confidence: 0.85),
        returnStart.add(const Duration(milliseconds: 1000)),
      );
      expect(second.shouldCapture, isTrue);
    });

    test('re-arms and fires again when page moves clearly', () {
      final tracker = AutoCaptureTracker();
      final t0 = DateTime(2026, 12, 5, 12, 0, 0);

      tracker.update(const ScanDetection(quad: baseQuad, confidence: 0.85), t0);
      expect(
        tracker
            .update(
              const ScanDetection(quad: baseQuad, confidence: 0.85),
              t0.add(const Duration(milliseconds: 1000)),
            )
            .shouldCapture,
        isTrue,
      );

      // Move clearly by 0.14 on X (0.14 / sqrt(2) ~= 9.9% >= 8%).
      final movedQuad = shiftQuad(baseQuad, 0.12, 0.08);
      final tMoved = t0.add(const Duration(milliseconds: 1400));
      final rearmed = tracker.update(
        ScanDetection(quad: movedQuad, confidence: 0.85),
        tMoved,
      );
      expect(rearmed.shouldCapture, isFalse);
      expect(rearmed.status, AutoCaptureStatus.holding);

      final second = tracker.update(
        ScanDetection(quad: movedQuad, confidence: 0.85),
        tMoved.add(const Duration(milliseconds: 1000)),
      );
      expect(second.shouldCapture, isTrue);
    });
  });
}
