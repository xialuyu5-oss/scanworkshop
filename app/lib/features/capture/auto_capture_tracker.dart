import 'dart:math' as math;

import '../../engine/scan_engine.dart';
import 'frame_signature.dart';

/// Current state of the automatic capture detector.
enum AutoCaptureStatus {
  /// Waiting for paper edges or clear print.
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
/// Track the scene and its edges separately. A page can sit still while the
/// detector jumps between the paper and an illustration. That can earn a
/// shutter after a longer hold, but never permission to crop.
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

  /// Minimum hold for a steady page with reliable edges.
  final Duration holdDuration;

  /// Corner movement fraction of the frame diagonal that re-arms auto capture.
  final double rearmMoveThreshold;

  /// How long the document must be absent to re-arm auto capture.
  final Duration rearmAbsentDuration;

  ScanQuad? _anchorQuad;
  ScanQuad? _latestQuad;
  DateTime? _edgesSince;
  bool _edgesDisagreed = false;
  DateTime? _lastSample;
  FrameSignature? _lastFrame;
  FrameSignature? _anchorFrame;
  DateTime? _stableSince;
  ScanQuad? _capturedAnchor;
  FrameSignature? _capturedFrame;
  DateTime? _absentSince;
  bool _waitingForFirstOutline = false;
  ({ScanQuad? quad, FrameSignature? frame, bool waiting})? _beforeCapture;

  /// Never show a guessed or single-frame outline.
  ScanQuad? get outline => _edgesSince == _lastSample ? null : _latestQuad;

  /// No analysis at all (e.g. a manual shot) leaves the still in charge.
  bool get conflictingEdges =>
      _lastSample != null &&
      (_edgesSince == null ||
          _lastSample!.difference(_edgesSince!) < holdDuration);

  /// A quick manual shot can use a matching still if the short live sequence
  /// has been consistent throughout. Never relax the automatic shutter hold.
  bool canConfirmEarly(DateTime now) {
    final last = _lastSample, start = _edgesSince;
    if (last == null ||
        start == null ||
        _edgesDisagreed ||
        _lastFrame?.sharp == false) {
      return false;
    }
    final age = now.difference(last);
    return !age.isNegative &&
        age <= const Duration(milliseconds: 350) &&
        last.difference(start) >= const Duration(milliseconds: 300);
  }

  /// Maximum corner shift between [a] and [b], expressed as a fraction of the
  /// normalised unit-square diagonal (`sqrt(2)`).
  static double maxCornerDriftFraction(ScanQuad a, ScanQuad b) {
    final maxDist = math.max(
      math.max(_distance(a.tl, b.tl), _distance(a.tr, b.tr)),
      math.max(_distance(a.br, b.br), _distance(a.bl, b.bl)),
    );
    return maxDist / math.sqrt2;
  }

  static const _searching = AutoCaptureUpdate(
    status: AutoCaptureStatus.searching,
    shouldCapture: false,
    progress: 0,
  );
  static const _cooldown = AutoCaptureUpdate(
    status: AutoCaptureStatus.cooldown,
    shouldCapture: false,
    progress: 0,
  );

  /// [detection] must already have passed the automatic crop geometry checks.
  /// Without a frame signature only the continuous four-edge path is available.
  AutoCaptureUpdate update(
    ScanDetection? detection,
    DateTime now, {
    FrameSignature? frame,
    bool automatic = true,
  }) {
    final last = _lastSample;
    if (last != null &&
        (now.isBefore(last) ||
            (frame != null &&
                now.difference(last) > const Duration(milliseconds: 650)))) {
      interrupt();
    }
    _lastSample = now;
    _lastFrame = frame;
    final quad =
        detection != null &&
            detection.confidence >= minConfidence &&
            detection.confidence <= 1
        ? detection.quad
        : null;
    final moved =
        quad == null ||
        _anchorQuad == null ||
        maxCornerDriftFraction(quad, _anchorQuad!) > maxCornerDrift;
    if (moved) {
      if (_anchorQuad != null || quad == null) _edgesDisagreed = true;
      _anchorQuad = quad;
      _edgesSince = quad == null ? null : now;
    }
    _latestQuad = quad;
    if (!automatic) return _searching;

    final printed = frame?.hasPrint ?? false;
    if (quad == null && !printed) {
      _stableSince = null;
      if (_capturedAnchor != null || _capturedFrame != null) {
        // Losing just the detector on a stationary page is not a page turn.
        final stillVisible =
            frame != null &&
            (frame.sharp ||
                (_capturedFrame != null &&
                    frame.compare(_capturedFrame!).steady));
        _absentSince = stillVisible ? null : _absentSince ?? now;
      }
      return _searching;
    }
    if (frame != null && !frame.sharp) {
      _stableSince = null;
      _absentSince = null;
      return _searching;
    }
    if (_waitingForFirstOutline) {
      markCaptured(quad);
      return _cooldown;
    }
    if (_absentSince != null &&
        now.difference(_absentSince!) >= rearmAbsentDuration) {
      _capturedAnchor = null;
      _capturedFrame = null;
    }
    _absentSince = null;
    if (_capturedAnchor != null || _capturedFrame != null) {
      final change = frame != null && _capturedFrame != null
          ? frame.compare(_capturedFrame!)
          : null;
      final shifted =
          quad != null &&
          _capturedAnchor != null &&
          maxCornerDriftFraction(quad, _capturedAnchor!) >= rearmMoveThreshold;
      // Keep the captured reference until the *new* page completes its hold.
      // A passing hand must not unlock the old page when it moves away.
      if (change?.newPage != true && !(shifted && (change?.moved ?? true))) {
        _stableSince = null;
        return _cooldown;
      }
    }

    final steady = frame != null && _anchorFrame != null
        ? frame.compare(_anchorFrame!).steady
        : frame == _anchorFrame;
    if (_stableSince == null || !steady || (moved && !printed)) {
      _anchorFrame = frame;
      _stableSince = now;
    }
    final requiredHold = conflictingEdges && printed
        ? holdDuration + const Duration(milliseconds: 400)
        : holdDuration;
    final elapsed = now.difference(_stableSince!);
    if (elapsed >= requiredHold && (!conflictingEdges || printed)) {
      markCaptured(conflictingEdges ? null : quad);
      return const AutoCaptureUpdate(
        status: AutoCaptureStatus.triggered,
        shouldCapture: true,
        progress: 1.0,
      );
    }

    final progress = requiredHold.inMicroseconds > 0
        ? (elapsed.inMicroseconds / requiredHold.inMicroseconds).clamp(0.0, 1.0)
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
    _stableSince = null;
    _absentSince = null;
    _beforeCapture = (
      quad: _capturedAnchor,
      frame: _capturedFrame,
      waiting: _waitingForFirstOutline,
    );
    _capturedAnchor = quad;
    _capturedFrame = quad != null || _lastFrame?.hasPrint == true
        ? _lastFrame
        : null;
    _waitingForFirstOutline = quad == null && _capturedFrame == null;
  }

  /// The shutter reserves a page before the camera and import have succeeded.
  /// A failed attempt must not replace the last saved page on manual retry.
  void finishCapture({required bool saved}) {
    final before = _beforeCapture;
    if (!saved && before != null) {
      _capturedAnchor = before.quad;
      _capturedFrame = before.frame;
      _waitingForFirstOutline = before.waiting;
    }
    _beforeCapture = null;
  }

  /// Bad, late or missing frames cannot prove stability or a page change.
  void interrupt() {
    _anchorQuad = null;
    _latestQuad = null;
    _edgesSince = null;
    _edgesDisagreed = false;
    _lastSample = null;
    _lastFrame = null;
    _anchorFrame = null;
    _stableSince = null;
    _absentSince = null;
  }

  /// Clears all stability and cooldown state.
  void reset() {
    interrupt();
    _beforeCapture = null;
    _capturedAnchor = null;
    _capturedFrame = null;
    _waitingForFirstOutline = false;
  }

  static double _distance(ScanPoint a, ScanPoint b) {
    final dx = a.x - b.x;
    final dy = a.y - b.y;
    return math.sqrt(dx * dx + dy * dy);
  }
}
