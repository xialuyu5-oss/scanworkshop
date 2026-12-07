import 'dart:math' as math;

import '../../engine/scan_engine.dart';

/// Current state of the automatic capture detector.
enum AutoCaptureStatus {
  /// Waiting for a confident document outline.
  searching,

  /// A document is detected and staying still; waiting for [AutoCaptureTracker.holdDuration].
  holding,

  /// Stability reached and capture should trigger on this update.
  triggered,

  /// Already captured the current sheet; waiting for it to leave or move clearly.
  cooldown,
}

/// Outcome of feeding one detection frame into [AutoCaptureTracker.update].
class AutoCaptureUpdate {
  const AutoCaptureUpdate({
    required this.status,
    required this.shouldCapture,
    required this.progress,
  });

  final AutoCaptureStatus status;
  final bool shouldCapture;

  /// Stability hold progress in `0.0..1.0`.
  final double progress;
}

/// Plain-Dart stability tracker that decides when auto capture should fire.
///
/// Triggers once when detection confidence is at least [minConfidence] and
/// every corner stays within [maxCornerDrift] of the frame diagonal for
/// [holdDuration]. After firing, it stays in cooldown until the page leaves
/// (no valid detection for [rearmAbsentDuration]) or moves by at least
/// [rearmMoveThreshold] of the frame diagonal.
class AutoCaptureTracker {
  AutoCaptureTracker({
    this.minConfidence = 0.6,
    this.maxCornerDrift = 0.02,
    this.holdDuration = const Duration(milliseconds: 1000),
    this.rearmMoveThreshold = 0.08,
    this.rearmAbsentDuration = const Duration(milliseconds: 300),
  });

  /// Minimum detection confidence required to consider a document present.
  final double minConfidence;

  /// Maximum corner displacement as a fraction of the frame diagonal (`sqrt(2)`).
  final double maxCornerDrift;

  /// How long corners must remain stable before triggering capture.
  final Duration holdDuration;

  /// Corner movement fraction of the frame diagonal that re-arms auto capture.
  final double rearmMoveThreshold;

  /// How long the document must be absent to re-arm auto capture.
  final Duration rearmAbsentDuration;

  ScanQuad? _anchorQuad;
  DateTime? _stableSince;
  ScanQuad? _capturedAnchor;
  DateTime? _absentSince;

  /// Maximum corner shift between [a] and [b], expressed as a fraction of the
  /// normalised unit-square diagonal (`sqrt(2)`).
  static double maxCornerDriftFraction(ScanQuad a, ScanQuad b) {
    final maxDist = math.max(
      math.max(_distance(a.tl, b.tl), _distance(a.tr, b.tr)),
      math.max(_distance(a.br, b.br), _distance(a.bl, b.bl)),
    );
    return maxDist / math.sqrt2;
  }

  /// Feeds the latest [detection] observed at [now] and returns whether auto
  /// capture should fire.
  AutoCaptureUpdate update(ScanDetection? detection, DateTime now) {
    final valid = detection != null && detection.confidence >= minConfidence;

    if (_capturedAnchor != null) {
      if (!valid) {
        _absentSince ??= now;
        if (now.difference(_absentSince!) >= rearmAbsentDuration) {
          _capturedAnchor = null;
          _absentSince = null;
        }
        return const AutoCaptureUpdate(
          status: AutoCaptureStatus.searching,
          shouldCapture: false,
          progress: 0,
        );
      }

      _absentSince = null;
      final shift = maxCornerDriftFraction(detection.quad, _capturedAnchor!);
      if (shift >= rearmMoveThreshold) {
        _capturedAnchor = null;
        _anchorQuad = detection.quad;
        _stableSince = now;
        return const AutoCaptureUpdate(
          status: AutoCaptureStatus.holding,
          shouldCapture: false,
          progress: 0,
        );
      }

      return const AutoCaptureUpdate(
        status: AutoCaptureStatus.cooldown,
        shouldCapture: false,
        progress: 0,
      );
    }

    if (!valid) {
      _anchorQuad = null;
      _stableSince = null;
      return const AutoCaptureUpdate(
        status: AutoCaptureStatus.searching,
        shouldCapture: false,
        progress: 0,
      );
    }

    final anchor = _anchorQuad;
    if (anchor == null || _stableSince == null) {
      _anchorQuad = detection.quad;
      _stableSince = now;
      return const AutoCaptureUpdate(
        status: AutoCaptureStatus.holding,
        shouldCapture: false,
        progress: 0,
      );
    }

    final drift = maxCornerDriftFraction(detection.quad, anchor);
    if (drift > maxCornerDrift) {
      _anchorQuad = detection.quad;
      _stableSince = now;
      return const AutoCaptureUpdate(
        status: AutoCaptureStatus.holding,
        shouldCapture: false,
        progress: 0,
      );
    }

    final elapsed = now.difference(_stableSince!);
    if (elapsed >= holdDuration) {
      _capturedAnchor = detection.quad;
      _absentSince = null;
      _anchorQuad = null;
      _stableSince = null;
      return const AutoCaptureUpdate(
        status: AutoCaptureStatus.triggered,
        shouldCapture: true,
        progress: 1.0,
      );
    }

    final progress = holdDuration.inMicroseconds > 0
        ? (elapsed.inMicroseconds / holdDuration.inMicroseconds).clamp(0.0, 1.0)
        : 1.0;
    return AutoCaptureUpdate(
      status: AutoCaptureStatus.holding,
      shouldCapture: false,
      progress: progress,
    );
  }

  /// Marks [quad] as already captured (for example after a manual shutter tap)
  /// so auto capture waits for the page to leave or move before firing again.
  void markCaptured(ScanQuad? quad) {
    _anchorQuad = null;
    _stableSince = null;
    _absentSince = null;
    _capturedAnchor = quad;
  }

  /// Clears all stability and cooldown state.
  void reset() {
    _anchorQuad = null;
    _stableSince = null;
    _capturedAnchor = null;
    _absentSince = null;
  }

  static double _distance(ScanPoint a, ScanPoint b) {
    final dx = a.x - b.x;
    final dy = a.y - b.y;
    return math.sqrt(dx * dx + dy * dy);
  }
}
