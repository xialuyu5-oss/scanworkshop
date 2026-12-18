import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/settings.dart';
import '../../engine/engine_provider.dart';
import '../../engine/page_draft.dart';
import '../../engine/scan_engine.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import 'auto_capture_tracker.dart';
import 'camera_device.dart';
import 'capture_temp_dir.dart';
import 'frame_signature.dart';
import 'luma_preview.dart';
import 'page_crop.dart';
import 'quad_geometry.dart';

enum _ViewfinderOption {
  alternate,
  darker,
  normal,
  brighter,
  compact,
  standard,
  high,
}

// Keep the recovery choice across review, retake and subsequent camera routes.
final _alternateViewfinder = NotifierProvider<_ViewfinderPreference, bool>(
  _ViewfinderPreference.new,
);

class _ViewfinderPreference extends Notifier<bool> {
  @override
  bool build() => false;

  void select(bool enabled) => state = enabled;
}

/// Full-frame dark viewfinder with live document detection and auto capture.
///
/// Returns the captured [PageDraft] list in capture order when the user taps
/// Review (or immediately after one capture when [singleShot] is `true`), or
/// `null` when cancelled.
class CameraScreen extends ConsumerStatefulWidget {
  const CameraScreen({
    super.key,
    this.singleShot = false,
    this.clock = DateTime.now,
    this.minDetectInterval = const Duration(milliseconds: 165),
  });

  /// When `true`, captures one page and pops immediately (used by Retake).
  final bool singleShot;

  /// Clock used for live-detection throttling and auto-capture timing.
  final DateTime Function() clock;

  /// Minimum interval between consecutive live detections (~6 Hz by default).
  final Duration minDetectInterval;

  @override
  ConsumerState<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends ConsumerState<CameraScreen>
    with WidgetsBindingObserver {
  CameraSession? _session;
  CaptureResolution? _resolutionOverride;
  CameraErrorKind? _errorKind;
  bool _opening = true;
  AppLifecycleState _lifecycle = AppLifecycleState.resumed;
  bool _reopenOnResume = false;
  bool _hadErrorBeforeInterruption = false;

  bool get _backgrounded =>
      _lifecycle == AppLifecycleState.hidden ||
      _lifecycle == AppLifecycleState.paused ||
      _lifecycle == AppLifecycleState.detached;

  CaptureFlashMode _flashMode = CaptureFlashMode.off;
  bool _autoCapture = true;
  bool _isCapturing = false;
  bool _leaving = false;
  bool _analysisAvailable = true;
  bool _alternatePreview = false;
  Timer? _frameDeadline;
  bool _sawPreview = false;
  bool _receivedLuma = false;
  DateTime? _darkSince;
  bool _dark = false;
  double _exposure = 0;
  final _lumaPreview = LumaPreview();
  Future<void> _cameraWork = Future<void>.value();

  DateTime? _pendingEdgesSince;
  DateTime? _lastSampleAt;
  final _outline = ValueNotifier<ScanQuad?>(null);
  static const _searching = (
    status: AutoCaptureStatus.searching,
    progress: 0.0,
  );
  final _hold = ValueNotifier(_searching);
  final _darkTheme = buildTheme(Brightness.dark);

  final AutoCaptureTracker _tracker = AutoCaptureTracker();
  final List<PageDraft> _capturedPages = [];
  bool _handedOff = false;
  int _openGeneration = 0;
  int _detectionEpoch = 0;

  @override
  void initState() {
    super.initState();
    _alternatePreview = ref.read(_alternateViewfinder);
    _lumaPreview.addListener(_onPreviewChanged);
    _lifecycle =
        WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_openCamera());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (!_handedOff) {
      for (final page in _capturedPages) {
        unawaited(_deleteTemporaryStill(page.sourcePath));
      }
    }
    _frameDeadline?.cancel();
    _lumaPreview.removeListener(_onPreviewChanged);
    _outline.dispose();
    _hold.dispose();
    _lumaPreview.dispose();
    _openGeneration += 1;
    final session = _session;
    _session = null;
    if (session != null) {
      unawaited(_cameraWork.then((_) => _release(session)));
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_leaving) return;
    if (_lifecycle == AppLifecycleState.resumed && state != _lifecycle) {
      _hadErrorBeforeInterruption = _errorKind != null;
    }
    _lifecycle = state;
    switch (state) {
      case AppLifecycleState.inactive:
        // A permission sheet can interrupt focus while initialize() is pending.
        if (_session != null) {
          _reopenOnResume = true;
          unawaited(_closeCamera());
        }
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        // An outstanding native prompt cannot be cancelled. Consume its result
        // once; release a granted session if it resolves in the background.
        _reopenOnResume |= _hadErrorBeforeInterruption;
        if (_session != null) {
          _reopenOnResume = true;
          unawaited(_closeCamera());
        }
      case AppLifecycleState.resumed:
        if (_reopenOnResume && _session == null && !_opening) {
          unawaited(_openCamera());
        }
        _reopenOnResume = false;
    }
  }

  Future<void> _openCamera() {
    final generation = ++_openGeneration;
    setState(() {
      _opening = true;
      _errorKind = null;
    });
    return _cameraWork = _cameraWork.then((_) => _activateCamera(generation));
  }

  Future<void> _activateCamera(int generation) async {
    if (!mounted || generation != _openGeneration) return;
    if (_backgrounded) {
      _reopenOnResume = true;
      setState(() => _opening = false);
      return;
    }
    try {
      final resolution =
          _resolutionOverride ?? ref.read(settingsProvider).captureResolution;
      final session = await ref
          .read(cameraBackendProvider)
          .open(resolution: resolution);
      if (!mounted || generation != _openGeneration) {
        await _release(session);
        return;
      }
      if (_backgrounded) {
        _reopenOnResume = true;
        setState(() => _opening = false);
        await _release(session);
        return;
      }
      setState(() {
        _session = session;
        _receivedLuma = false;
        _opening = false;
        _analysisAvailable = true;
        _sawPreview = false;
        _exposure = 0;
      });
      _watchFrames();
      // Preview and still capture do not depend on a working analyzer.
      try {
        await session
            .setFlashMode(_flashMode)
            .timeout(const Duration(seconds: 2));
      } catch (_) {
        // Some rear cameras have no controllable flash.
      }
      if (!mounted || generation != _openGeneration) return;
      try {
        await session
            .startLumaStream((frame) {
              if (generation == _openGeneration) _onLumaFrame(frame);
            })
            .timeout(const Duration(seconds: 8));
      } catch (_) {
        if (!mounted || generation != _openGeneration) return;
        // A late start acknowledgement must not tear down a live fallback.
        // Once valid frames arrive, only the frame deadline decides liveness.
        if (_receivedLuma) return;
        _frameDeadline?.cancel();
        setState(() {
          _analysisAvailable = false;
          _alternatePreview = false;
          _resetLiveDetection();
        });
      }
    } on CameraAccessException catch (e) {
      if (!mounted || generation != _openGeneration) return;
      setState(() {
        _opening = false;
        _errorKind = e.kind;
      });
    } catch (_) {
      if (!mounted || generation != _openGeneration) return;
      setState(() {
        _opening = false;
        _errorKind = CameraErrorKind.other;
      });
    }
  }

  Future<void> _closeCamera() {
    _frameDeadline?.cancel();
    _openGeneration += 1;
    final session = _session;
    _session = null;
    if (mounted) {
      setState(() {
        _resetLiveDetection();
        _opening = false;
      });
    }
    if (session == null) return _cameraWork;
    // CameraX teardown unbinds shared use cases. Never let it race a new open.
    return _cameraWork = _cameraWork.then((_) => _release(session));
  }

  Future<void> _release(CameraSession session) async {
    try {
      await session.dispose();
    } catch (_) {
      // The OS may already have reclaimed the camera on backgrounding.
    }
  }

  void _resetLiveDetection() {
    _darkSince = null;
    _dark = false;
    _resetTracking();
    _lumaPreview.clear();
  }

  void _resetTracking() {
    // A stream interruption breaks the hold, not the last captured page.
    _tracker.interrupt();
    _detectionEpoch++;
    _outline.value = null;
    _hold.value = _searching;
    _lastSampleAt = null;
  }

  // The native texture is independent of the analysis stream. Never blank it
  // on a timeout; only the greyscale view depends on decoded frames.
  void _watchFrames() {
    _frameDeadline?.cancel();
    if (_isCapturing || _leaving || _session == null) return;
    _frameDeadline = Timer(const Duration(seconds: 4), () {
      if (!mounted || _session == null || _leaving || _isCapturing) return;
      setState(() {
        _analysisAvailable = false;
        _resetLiveDetection();
      });
    });
  }

  void _onPreviewChanged() {
    if (_lumaPreview.image == null || !_alternatePreview) return;
    _watchFrames();
    if (!_sawPreview || !_analysisAvailable) {
      setState(() {
        _sawPreview = true;
        _analysisAvailable = true;
      });
    }
  }

  void _onLumaFrame(CameraLumaFrame frame) {
    if (!mounted || _leaving || _lifecycle != AppLifecycleState.resumed) return;
    if (!frame.hasVisiblePlane) {
      _resetTracking();
      return;
    }
    _receivedLuma = true;
    final now = widget.clock();
    if (_alternatePreview) {
      _lumaPreview.offer(frame, now);
    } else {
      _watchFrames();
      if (!_analysisAvailable) setState(() => _analysisAvailable = true);
    }
    if (isDarkPlane(frame)) {
      // Invalidate an in-flight detection immediately, even before the warning
      // becomes visible. Do not carry the previous hold across a covered lens.
      if (_darkSince == null) {
        _darkSince = now;
        _resetTracking();
      }
      if (!_dark &&
          now.difference(_darkSince!) >= const Duration(milliseconds: 900)) {
        setState(() => _dark = true);
      }
      return;
    }
    _darkSince = null;
    if (_dark) setState(() => _dark = false);
    if (_alternatePreview && _lumaPreview.image == null) return;
    if (_isCapturing) return;
    final last = _lastSampleAt;
    if (last != null && now.difference(last) < widget.minDetectInterval) {
      return;
    }

    // Allow a slow edge fit a second frame, but never queue more native work
    // behind it. Fresh print samples can still earn a full-image capture.
    final pending = _pendingEdgesSince;
    if (pending != null &&
        now.difference(pending) < const Duration(milliseconds: 350)) {
      return;
    }
    _lastSampleAt = now;
    unawaited(_runLiveDetection(frame, now));
  }

  Future<void> _runLiveDetection(
    CameraLumaFrame frame,
    DateTime sampledAt,
  ) async {
    final generation = _openGeneration;
    final epoch = _detectionEpoch;
    final rotation = frame.sensorOrientation;
    // Sample and copy before the first await: the camera owns the Y buffer.
    final signature = FrameSignature.sample(frame);
    ScanDetection? detection;
    if (_pendingEdgesSince == null) {
      _pendingEdgesSince = sampledAt;
      try {
        detection = await ref
            .read(scanEngineProvider)
            .detectDocumentLuma(
              luma: Uint8List.fromList(frame.luma),
              width: frame.width,
              height: frame.height,
              rowStride: frame.rowStride,
            );
      } catch (_) {
        // The frame is still usable for stability, not for cropping.
      } finally {
        // Reopening the camera invalidates the result, not the native work.
        _pendingEdgesSince = null;
      }
    }
    if (!mounted ||
        generation != _openGeneration ||
        epoch != _detectionEpoch ||
        sampledAt != _lastSampleAt ||
        _isCapturing ||
        _leaving ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (widget.clock().difference(sampledAt) >
        const Duration(milliseconds: 650)) {
      _resetTracking();
      return;
    }
    final uprightDetection = pageOutline(detection) == null
        ? null
        : ScanDetection(
            quad: mapSensorQuadToUpright(detection!.quad, rotation),
            confidence: detection.confidence,
          );
    final update = _tracker.update(
      uprightDetection,
      sampledAt,
      frame: signature,
      automatic: _autoCapture,
    );

    // A detector sample should not rebuild the native preview or the tray.
    _outline.value = _tracker.outline;
    _hold.value = (status: update.status, progress: update.progress);
    if (update.shouldCapture) {
      unawaited(_capturePage(fromAutoCapture: true));
    }
  }

  // Only camera-owned originals and unclaimed imports, never picker paths.
  Future<void> _deleteTemporaryStill(String path) async {
    try {
      await File(path).delete();
    } on FileSystemException {
      // The platform may have already evicted the cache entry.
    }
  }

  // Retry the import, not the shutter. Keep the shot and its live evidence
  // together until a complete working copy exists or the user discards it.
  Future<String?> _importStill(ScanEngine engine, String rawPath) async {
    final tempDir = ref.read(captureTempDirProvider);
    while (mounted) {
      String? path;
      try {
        path = await createCaptureTempFilePath(await tempDir(), prefix: 'scan');
        await engine.importImage(inputPath: rawPath, outputPath: path);
        return path;
      } catch (_) {
        if (path != null) await _deleteTemporaryStill(path);
      }
      if (!mounted) return null;
      setState(() => _autoCapture = false);
      final l10n = AppLocalizations.of(context);
      final retry = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => PopScope<bool>(
          canPop: false,
          child: AlertDialog(
            scrollable: true,
            content: Text(l10n.captureImportFailed),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(l10n.captureDiscardConfirm),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(l10n.commonRetry),
              ),
            ],
          ),
        ),
      );
      if (retry != true) return null;
    }
    return null;
  }

  void _abortCapture() {
    setState(() {
      _isCapturing = false;
      // Persistent camera or storage failures need a deliberate retry.
      _autoCapture = false;
      _tracker.finishCapture(saved: false);
    });
  }

  Future<void> _capturePage({required bool fromAutoCapture}) async {
    final session = _session;
    if (session == null || _isCapturing || _leaving) return;

    final preview = _outline.value;
    final conflictingEdges = _tracker.conflictingEdges;
    final allowEarlyMatch =
        !fromAutoCapture &&
        conflictingEdges &&
        _tracker.canConfirmEarly(widget.clock());
    setState(() => _isCapturing = true);
    _frameDeadline?.cancel();
    _detectionEpoch++;

    if (!fromAutoCapture) {
      _tracker.markCaptured(preview);
    }
    _tracker.interrupt();
    _outline.value = null;
    _hold.value = _searching;

    String? raw;
    String? unfinished;
    try {
      final rawPath = await session.takePicture();
      if (session is TemporaryStillSession) raw = rawPath;
      if (!mounted) return;
      final engine = ref.read(scanEngineProvider);
      final importedPath = await _importStill(engine, rawPath);
      if (importedPath == null) {
        if (mounted) _abortCapture();
        return;
      }
      unfinished = importedPath;
      if (!mounted) return;
      final draft = await draftFromStill(
        engine,
        importedPath,
        ref.read(settingsProvider).defaultFilter,
        preview: preview,
        conflictingEdges: conflictingEdges,
        allowEarlyMatch: allowEarlyMatch,
      );
      if (!mounted) return;

      if (widget.singleShot) {
        await _leave([draft]);
        if (_handedOff) unfinished = null;
        return;
      }

      setState(() {
        _capturedPages.add(draft);
        _tracker.finishCapture(saved: true);
        unfinished = null;
        _isCapturing = false;
      });
    } catch (_) {
      if (!mounted) return;
      _abortCapture();
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.captureCaptureFailed)));
    } finally {
      if (mounted && _session != null && _analysisAvailable) _watchFrames();
      // Keep the camera file until the draft is accepted or the attempt ends.
      if (raw != null) await _deleteTemporaryStill(raw);
      final failedPath = unfinished;
      if (failedPath != null) await _deleteTemporaryStill(failedPath);
    }
  }

  Future<void> _cycleFlashMode() async {
    final next = switch (_flashMode) {
      CaptureFlashMode.off => CaptureFlashMode.auto,
      CaptureFlashMode.auto => CaptureFlashMode.torch,
      CaptureFlashMode.torch => CaptureFlashMode.off,
    };
    setState(() => _flashMode = next);
    final session = _session;
    if (session != null) {
      await session.setFlashMode(next);
    }
  }

  void _toggleAutoCapture() {
    if (_isCapturing) return;
    setState(() {
      _autoCapture = !_autoCapture;
      _resetTracking();
    });
  }

  Future<void> _leave(List<PageDraft>? result) async {
    if (_leaving) return;
    _leaving = true;
    await _closeCamera();
    if (!mounted) return;
    _handedOff = result != null;
    Navigator.of(context).pop<List<PageDraft>>(result);
  }

  void _finishCapture() {
    if (_capturedPages.isEmpty || _isCapturing) return;
    unawaited(_leave(List<PageDraft>.of(_capturedPages)));
  }

  Future<void> _handleClose() async {
    if (_leaving || _isCapturing) return;
    if (_capturedPages.isEmpty) {
      await _leave(null);
      return;
    }
    final shouldDiscard = await _confirmDiscard(context);
    if (shouldDiscard && mounted) {
      await _leave(null);
    }
  }

  Future<bool> _confirmDiscard(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.captureDiscardTitle),
        content: Text(l10n.captureDiscardBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.captureKeepEditing),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.captureDiscardConfirm),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  String _hintText(AppLocalizations l10n, AutoCaptureStatus status) {
    if (_isCapturing) return l10n.captureHintCapturing;
    if (_dark) return l10n.captureTooDark;
    if (!_analysisAvailable) return l10n.captureManualFallback;
    if (_autoCapture && status == AutoCaptureStatus.holding) {
      return l10n.captureHintHoldStill;
    }
    final lastPage = _capturedPages.lastOrNull;
    if (lastPage?.suggestedCrop != null) return l10n.captureHintTilt;
    if (lastPage?.cropReview == CropReview.fullImage) {
      return l10n.captureHintReview;
    }
    if (lastPage?.cropReview == CropReview.inferred) {
      return l10n.captureHintInferred;
    }
    return _capturedPages.isEmpty
        ? l10n.captureHintPoint
        : l10n.captureHintNext;
  }

  IconData _flashIcon() {
    return switch (_flashMode) {
      CaptureFlashMode.off => LucideIcons.zapOff,
      CaptureFlashMode.auto => LucideIcons.zap,
      CaptureFlashMode.torch => LucideIcons.flashlight,
    };
  }

  String _flashTooltip(AppLocalizations l10n) {
    return switch (_flashMode) {
      CaptureFlashMode.off => l10n.captureFlashOff,
      CaptureFlashMode.auto => l10n.captureFlashAuto,
      CaptureFlashMode.torch => l10n.captureFlashTorch,
    };
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: _darkTheme,
      child: Builder(
        builder: (context) {
          final sw = context.sw;
          final l10n = AppLocalizations.of(context);
          final textTheme = Theme.of(context).textTheme;

          return PopScope<List<PageDraft>?>(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) {
                unawaited(_handleClose());
              }
            },
            child: Scaffold(
              backgroundColor: sw.bgCanvas,
              body: LayoutBuilder(
                builder: (context, bounds) {
                  final rail =
                      bounds.maxWidth >= SwBreakpoints.medium &&
                      bounds.maxWidth > bounds.maxHeight &&
                      _session != null;
                  final safe = MediaQuery.paddingOf(context);
                  final trayLength = rail
                      ? bounds.maxHeight - safe.vertical
                      : bounds.maxWidth - safe.horizontal;
                  final label = MediaQuery.textScalerOf(context)
                      .scale(textTheme.labelLarge!.fontSize!);
                  final compact = trayLength < 18 * label;
                  final live = _session != null && _errorKind == null;
                  final waiting =
                      live && _alternatePreview && _lumaPreview.image == null;
                  final view = SafeArea(
                    right: !rail,
                    child: Column(
                      children: [
                        _buildTopBar(
                          context,
                          sw,
                          l10n,
                          textTheme,
                          compact: compact,
                        ),
                        if (live && !waiting)
                          ValueListenableBuilder(
                            valueListenable: _hold,
                            builder: (_, hold, _) => _buildHintPill(
                              sw,
                              l10n,
                              textTheme,
                              hold.status,
                              hold.progress,
                            ),
                          ),
                        Expanded(
                          child: waiting
                              ? _previewRecovery(l10n)
                              : _buildPreviewLayer(context, sw),
                        ),
                        if (!rail && live) _buildBottomBar(sw, l10n),
                      ],
                    ),
                  );
                  if (!rail) return view;
                  return Row(
                    children: [
                      Expanded(child: view),
                      SafeArea(
                        left: false,
                        child: SizedBox(
                          width: 156,
                          child: _buildBottomBar(sw, l10n, vertical: true),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _selectViewfinderOption(_ViewfinderOption option) async {
    if (_isCapturing || _leaving || _session == null) return;
    if (option == _ViewfinderOption.alternate) {
      setState(() {
        _alternatePreview = !_alternatePreview;
        _sawPreview = false;
        _resetLiveDetection();
      });
      if (_analysisAvailable) _watchFrames();
      ref.read(_alternateViewfinder.notifier).select(_alternatePreview);
      return;
    }
    final ev = switch (option) {
      _ViewfinderOption.darker => -1.0,
      _ViewfinderOption.normal => 0.0,
      _ViewfinderOption.brighter => 1.0,
      _ => null,
    };
    if (ev != null) {
      final session = _session;
      if (session is! CameraExposureControl) return;
      double? applied;
      try {
        applied = await (session as CameraExposureControl).setExposure(ev);
      } catch (_) {
        // Device capability and availability may change after the menu opens.
      }
      if (!mounted || _session != session) return;
      if (applied == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context).captureExposureUnavailable,
            ),
          ),
        );
      } else {
        setState(() => _exposure = applied!);
      }
      return;
    }
    final next = switch (option) {
      _ViewfinderOption.compact => CaptureResolution.compact,
      _ViewfinderOption.standard => CaptureResolution.standard,
      _ViewfinderOption.high => CaptureResolution.high,
      _ => null,
    };
    if (next == null ||
        next ==
            (_resolutionOverride ??
                ref.read(settingsProvider).captureResolution)) {
      return;
    }
    _resolutionOverride = next;
    _restartCamera();
  }

  void _restartCamera() {
    if (_opening || _leaving || _isCapturing || _session == null) return;
    unawaited(_closeCamera());
    unawaited(_openCamera());
  }

  Widget _previewRecovery(AppLocalizations l10n) {
    final waiting = _analysisAvailable || _isCapturing;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(SwSpace.s16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                waiting
                    ? l10n.captureWaitingFrame
                    : _sawPreview
                    ? l10n.captureFrameLost
                    : l10n.captureNoFrame,
                textAlign: TextAlign.center,
              ),
            ),
            if (!waiting) ...[
              const SizedBox(height: SwSpace.s12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: SwSpace.s8,
                runSpacing: SwSpace.s8,
                children: [
                  OutlinedButton(
                    onPressed: () =>
                        _selectViewfinderOption(_ViewfinderOption.alternate),
                    child: Text(l10n.captureNativePreview),
                  ),
                  FilledButton(
                    onPressed: _restartCamera,
                    child: Text(l10n.commonRetry),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewLayer(BuildContext context, SwColors sw) {
    if (_leaving) return const SizedBox.shrink();
    if (_opening) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = _errorKind;
    if (error != null) {
      return _buildErrorState(context, sw, error);
    }
    if (_session == null) {
      // Do not show a stale camera frame or an error when focus alone was lost.
      return SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(SwSpace.s24),
            child: Text(
              AppLocalizations.of(context).capturePreviewPaused,
              style: Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(color: sw.contentPrimary),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final session = _session!;
    // Fit the full frame between the controls. Paint in that exact rectangle
    // so neither the texture nor its outline can be clipped by a second fit.
    Widget viewport(Size contentSize, Widget preview) => Center(
      child: AspectRatio(
        aspectRatio: contentSize.aspectRatio,
        child: Stack(
          fit: StackFit.expand,
          children: [
            preview,
            IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _LiveQuadOverlayPainter(
                    outline: _outline,
                    strokeColor: sw.scanHighlight,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (_alternatePreview) {
      return ListenableBuilder(
        listenable: _lumaPreview,
        builder: (_, _) {
          final image = _lumaPreview.image;
          if (image == null) return const SizedBox.shrink();
          final turns = _lumaPreview.quarterTurns;
          return viewport(
            uprightPreviewSize(
              Size(image.width.toDouble(), image.height.toDouble()),
              turns * 90,
            ),
            RotatedBox(
              quarterTurns: turns,
              child: RawImage(image: image, fit: BoxFit.fill),
            ),
          );
        },
      );
    }
    final raw = session.previewSize;
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final size = landscape == (raw.width >= raw.height)
        ? raw
        : Size(raw.height, raw.width);
    return viewport(size, session.buildPreview(context));
  }

  Widget _buildTopBar(
    BuildContext context,
    SwColors sw,
    AppLocalizations l10n,
    TextTheme textTheme, {
    required bool compact,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: SwSpace.s12,
        vertical: SwSpace.s8,
      ),
      child: Row(
        children: [
          _OverlayIconButton(
            icon: LucideIcons.x,
            tooltip: l10n.commonClose,
            onPressed: _handleClose,
          ),
          const Spacer(),
          if (_session != null && _errorKind == null) ...[
            PopupMenuButton<_ViewfinderOption>(
              enabled: !_isCapturing,
              tooltip: l10n.captureViewfinderOptions,
              icon: const Icon(LucideIcons.ellipsisVertical),
              onSelected: _selectViewfinderOption,
              itemBuilder: (_) {
                final tier =
                    _resolutionOverride ??
                    ref.read(settingsProvider).captureResolution;
                return [
                  CheckedPopupMenuItem(
                    value: _ViewfinderOption.alternate,
                    checked: _alternatePreview,
                    enabled: _analysisAvailable || _alternatePreview,
                    child: Text(l10n.captureAlternatePreview),
                  ),
                  if (!_analysisAvailable || _dark)
                    PopupMenuItem(
                      onTap: _restartCamera,
                      child: Text(l10n.commonRetry),
                    ),
                  if (_session is CameraExposureControl) ...[
                    const PopupMenuDivider(),
                    for (final (option, ev, label) in [
                      (
                        _ViewfinderOption.darker,
                        -1,
                        l10n.captureExposureDarker,
                      ),
                      (_ViewfinderOption.normal, 0, l10n.captureExposureNormal),
                      (
                        _ViewfinderOption.brighter,
                        1,
                        l10n.captureExposureBrighter,
                      ),
                    ])
                      CheckedPopupMenuItem(
                        value: option,
                        checked: _exposure.sign == ev,
                        child: Text(label),
                      ),
                  ],
                  const PopupMenuDivider(),
                  for (final (option, resolution, label) in [
                    (
                      _ViewfinderOption.compact,
                      CaptureResolution.compact,
                      l10n.settingsCaptureResolutionCompact,
                    ),
                    (
                      _ViewfinderOption.standard,
                      CaptureResolution.standard,
                      l10n.settingsCaptureResolutionStandard,
                    ),
                    (
                      _ViewfinderOption.high,
                      CaptureResolution.high,
                      l10n.settingsCaptureResolutionHigh,
                    ),
                  ])
                    CheckedPopupMenuItem(
                      value: option,
                      checked: tier == resolution,
                      child: Text(label),
                    ),
                ];
              },
            ),
            _OverlayIconButton(
              icon: _flashIcon(),
              tooltip: _flashTooltip(l10n),
              onPressed: _cycleFlashMode,
            ),
            const SizedBox(width: SwSpace.s8),
            Flexible(
              flex: 5,
              child: Tooltip(
                message: l10n.captureModeTooltip,
                child: InkWell(
                  onTap: _analysisAvailable && !_dark
                      ? _toggleAutoCapture
                      : null,
                  borderRadius: BorderRadius.circular(SwRadius.full),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? SwSpace.s8 : SwSpace.s12,
                      vertical: SwSpace.s8,
                    ),
                    decoration: BoxDecoration(
                      color: _autoCapture && _analysisAvailable && !_dark
                          ? sw.bgSurface
                          : sw.overlayScrim,
                      borderRadius: BorderRadius.circular(SwRadius.full),
                      border: Border.all(
                        color: _autoCapture
                            ? sw.contentSecondary
                            : sw.borderDefault,
                      ),
                    ),
                    child: Text(
                      _autoCapture && _analysisAvailable && !_dark
                          ? l10n.captureModeAuto
                          : l10n.captureModeManual,
                      textAlign: TextAlign.center,
                      style: textTheme.labelMedium?.copyWith(
                        color: sw.contentPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHintPill(
    SwColors sw,
    AppLocalizations l10n,
    TextTheme textTheme,
    AutoCaptureStatus status,
    double progress,
  ) {
    return Semantics(
      liveRegion: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: SwSpace.s48),
        padding: const EdgeInsets.symmetric(
          horizontal: SwSpace.s16,
          vertical: SwSpace.s4,
        ),
        decoration: BoxDecoration(
          color: sw.overlayScrim,
          borderRadius: BorderRadius.circular(SwRadius.full),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_autoCapture &&
                status == AutoCaptureStatus.holding &&
                !_isCapturing) ...[
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  value: progress,
                  strokeWidth: 2,
                  color: sw.scanHighlight,
                ),
              ),
              const SizedBox(width: SwSpace.s8),
            ],
            Flexible(
              child: Text(
                _hintText(l10n, status),
                textAlign: TextAlign.center,
                style: textTheme.labelMedium?.copyWith(
                  color: sw.contentPrimary,
                ),
              ),
            ),
            if ((_dark || !_analysisAvailable) && !_isCapturing)
              IconButton(
                tooltip: l10n.commonRetry,
                onPressed: _restartCamera,
                icon: const Icon(LucideIcons.refreshCw),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar(
    SwColors sw,
    AppLocalizations l10n, {
    bool vertical = false,
  }) {
    final count = _capturedPages.length;
    final lastPage = count > 0 ? _capturedPages.last : null;

    final thumbnail = lastPage == null
        ? const SizedBox.square(dimension: 52)
        : _CapturedThumbnailBadge(
            imagePath: lastPage.sourcePath,
            count: count,
            tooltip: l10n.captureLastPageTooltip(count),
            onTap: _finishCapture,
          );
    final shutter = _ShutterButton(
      tooltip: l10n.captureShutterTooltip,
      disabled: _isCapturing,
      onPressed: () => _capturePage(fromAutoCapture: false),
    );
    final review = widget.singleShot
        ? const SizedBox.shrink()
        : FilledButton(
            style: FilledButton.styleFrom(
              shape: const StadiumBorder(),
              backgroundColor: sw.contentPrimary,
              foregroundColor: sw.bgSurface,
              padding: const EdgeInsets.symmetric(horizontal: SwSpace.s8),
            ),
            onPressed: count > 0 && !_isCapturing ? _finishCapture : null,
            child: Text(
              l10n.captureDoneCount(count),
              textAlign: TextAlign.center,
            ),
          );
    return Container(
      padding: const EdgeInsets.fromLTRB(
        SwSpace.s20,
        SwSpace.s16,
        SwSpace.s20,
        SwSpace.s24,
      ),
      color: sw.bgSurface,
      child: vertical
          ? Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [thumbnail, shutter, review],
            )
          : Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: thumbnail,
                  ),
                ),
                shutter,
                Expanded(
                  child: Align(alignment: Alignment.centerRight, child: review),
                ),
              ],
            ),
    );
  }

  Widget _buildErrorState(
    BuildContext context,
    SwColors sw,
    CameraErrorKind kind,
  ) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final (title, body, canRetry) = switch (kind) {
      CameraErrorKind.permissionDenied => (
        l10n.capturePermissionTitle,
        l10n.capturePermissionBody,
        true,
      ),
      CameraErrorKind.noCamera => (
        l10n.captureNoCameraTitle,
        l10n.captureNoCameraBody,
        false,
      ),
      CameraErrorKind.inUse => (
        l10n.captureCameraInUseTitle,
        l10n.captureCameraInUseBody,
        true,
      ),
      CameraErrorKind.other => (
        l10n.captureCameraErrorTitle,
        l10n.captureCameraErrorBody,
        true,
      ),
    };

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(top: SwSpace.s48),
        child: Center(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Padding(
                padding: const EdgeInsets.all(SwSpace.s24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.cameraOff,
                      size: 48,
                      color: sw.contentSecondary,
                    ),
                    const SizedBox(height: SwSpace.s16),
                    Text(
                      title,
                      style: textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: SwSpace.s8),
                    Text(
                      body,
                      style: textTheme.bodyMedium?.copyWith(
                        color: sw.contentSecondary,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: SwSpace.s24),
                    Wrap(
                      spacing: SwSpace.s12,
                      runSpacing: SwSpace.s8,
                      alignment: WrapAlignment.center,
                      children: [
                        OutlinedButton(
                          onPressed: _handleClose,
                          child: Text(l10n.commonClose),
                        ),
                        if (canRetry)
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: sw.contentPrimary,
                              foregroundColor: sw.bgSurface,
                            ),
                            onPressed: _openCamera,
                            child: Text(l10n.commonRetry),
                          ),
                        if (_capturedPages.isNotEmpty)
                          FilledButton(
                            onPressed: _finishCapture,
                            child: Text(
                              l10n.captureDoneCount(_capturedPages.length),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OverlayIconButton extends StatelessWidget {
  const _OverlayIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final sw = context.sw;
    return Material(
      color: sw.overlayScrim,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: IconButton(
        icon: Icon(icon, color: sw.contentOnAccent),
        tooltip: tooltip,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        onPressed: onPressed,
      ),
    );
  }
}

class _ShutterButton extends StatelessWidget {
  const _ShutterButton({
    required this.tooltip,
    required this.disabled,
    required this.onPressed,
  });

  final String tooltip;
  final bool disabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final sw = context.sw;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: !disabled,
        label: tooltip,
        child: InkResponse(
          onTap: disabled ? null : onPressed,
          radius: 40,
          child: AnimatedScale(
            scale: disabled ? 0.94 : 1,
            alignment: Alignment.center,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : kThemeAnimationDuration,
            curve: Curves.easeOut,
            child: SizedBox(
              width: 72,
              height: 72,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: disabled ? sw.contentSecondary : sw.contentOnAccent,
                    width: 4,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: disabled ? sw.contentTertiary : sw.contentOnAccent,
                    ),
                    child: disabled
                        ? Center(
                            child: SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: sw.bgCanvas,
                              ),
                            ),
                          )
                        : null,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CapturedThumbnailBadge extends StatelessWidget {
  const _CapturedThumbnailBadge({
    required this.imagePath,
    required this.count,
    required this.tooltip,
    required this.onTap,
  });

  final String imagePath;
  final int count;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final sw = context.sw;
    final textTheme = Theme.of(context).textTheme;

    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(SwRadius.sm),
          child: SizedBox(
            width: 56,
            height: 56,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(SwRadius.sm),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: sw.bgSurfaceAlt,
                          border: Border.all(
                            color: sw.contentOnAccent,
                            width: 1.5,
                          ),
                        ),
                        child: Image.file(
                          File(imagePath),
                          fit: BoxFit.cover,
                          cacheWidth:
                              (56 * MediaQuery.devicePixelRatioOf(context))
                                  .ceil(),
                          errorBuilder: (_, _, _) => Icon(
                            LucideIcons.fileText,
                            color: sw.contentSecondary,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  right: 0,
                  child: Container(
                    constraints: const BoxConstraints(
                      minWidth: 22,
                      minHeight: 22,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: SwSpace.s4),
                    decoration: BoxDecoration(
                      color: sw.accentPrimary,
                      borderRadius: BorderRadius.circular(SwRadius.full),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '$count',
                      style: textTheme.labelSmall?.copyWith(
                        color: sw.contentOnAccent,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LiveQuadOverlayPainter extends CustomPainter {
  _LiveQuadOverlayPainter({required this.outline, required this.strokeColor})
    : super(repaint: outline);

  final ValueNotifier<ScanQuad?> outline;
  final Color strokeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final quad = outline.value;
    if (quad == null) return;
    final rect = Offset.zero & size;
    final path = Path()
      ..addPolygon([
        for (final point in [quad.tl, quad.tr, quad.br, quad.bl])
          normalisedToWidget(point, rect),
      ], true);
    final strokePaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(path, strokePaint);
  }

  @override
  bool shouldRepaint(_LiveQuadOverlayPainter oldDelegate) =>
      oldDelegate.outline != outline || oldDelegate.strokeColor != strokeColor;
}
