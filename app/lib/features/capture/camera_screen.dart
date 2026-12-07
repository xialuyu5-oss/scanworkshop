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
import 'quad_geometry.dart';

/// Full-bleed dark camera screen with live document detection and auto capture.
///
/// Returns the captured [PageDraft] list in capture order when the user taps
/// Done (or immediately after one capture when [singleShot] is `true`), or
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
  CameraErrorKind? _errorKind;
  bool _opening = true;

  CaptureFlashMode _flashMode = CaptureFlashMode.off;
  bool _autoCapture = true;
  bool _isCapturing = false;
  bool _flashFeedback = false;

  bool _detectInFlight = false;
  DateTime? _lastDetectStarted;
  ScanQuad? _uprightQuad;
  AutoCaptureStatus _autoStatus = AutoCaptureStatus.searching;
  double _holdProgress = 0;

  final AutoCaptureTracker _tracker = AutoCaptureTracker();
  final List<PageDraft> _capturedPages = [];
  Timer? _feedbackTimer;
  int _openGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]),
    );
    unawaited(_openCamera());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _feedbackTimer?.cancel();
    _openGeneration += 1;
    final session = _session;
    _session = null;
    if (session != null) {
      unawaited(session.dispose());
    }
    unawaited(SystemChrome.setPreferredOrientations(const []));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(_closeCamera());
    } else if (state == AppLifecycleState.resumed) {
      if (_session == null && !_opening) {
        unawaited(_openCamera());
      }
    }
  }

  Future<void> _openCamera() async {
    final generation = ++_openGeneration;
    if (mounted) {
      setState(() {
        _opening = true;
        _errorKind = null;
      });
    }

    try {
      final resolution = ref.read(settingsProvider).captureResolution;
      final session = await ref
          .read(cameraBackendProvider)
          .open(resolution: resolution);
      if (!mounted || generation != _openGeneration) {
        unawaited(session.dispose());
        return;
      }
      _session = session;
      await session.setFlashMode(_flashMode);
      await session.startLumaStream(_onLumaFrame);
      if (!mounted || generation != _openGeneration) {
        unawaited(session.dispose());
        if (_session == session) _session = null;
        return;
      }
      setState(() {
        _opening = false;
        _errorKind = null;
      });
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

  Future<void> _closeCamera() async {
    _openGeneration += 1;
    _tracker.reset();
    _detectInFlight = false;
    final session = _session;
    _session = null;
    if (mounted) {
      setState(() {
        _uprightQuad = null;
        _autoStatus = AutoCaptureStatus.searching;
        _holdProgress = 0;
        _opening = false;
      });
    }
    if (session != null) {
      await session.dispose();
    }
  }

  void _onLumaFrame(CameraLumaFrame frame) {
    if (!mounted || _isCapturing || _detectInFlight) return;
    final now = widget.clock();
    final last = _lastDetectStarted;
    if (last != null && now.difference(last) < widget.minDetectInterval) {
      return;
    }

    _detectInFlight = true;
    _lastDetectStarted = now;
    // Copy luma bytes synchronously before returning so native buffers can be recycled safely.
    final lumaCopy = Uint8List.fromList(frame.luma);
    unawaited(
      _runLiveDetection(
        luma: lumaCopy,
        width: frame.width,
        height: frame.height,
        rowStride: frame.rowStride,
        sensorOrientation: frame.sensorOrientation,
      ),
    );
  }

  Future<void> _runLiveDetection({
    required Uint8List luma,
    required int width,
    required int height,
    required int rowStride,
    required int sensorOrientation,
  }) async {
    try {
      final engine = ref.read(scanEngineProvider);
      final detection = await engine.detectDocumentLuma(
        luma: luma,
        width: width,
        height: height,
        rowStride: rowStride,
      );
      if (!mounted) return;

      final uprightDetection = detection == null
          ? null
          : ScanDetection(
              quad: mapSensorQuadToUpright(detection.quad, sensorOrientation),
              confidence: detection.confidence,
            );

      AutoCaptureUpdate? update;
      if (_autoCapture && !_isCapturing) {
        update = _tracker.update(uprightDetection, widget.clock());
      }

      setState(() {
        _uprightQuad = uprightDetection?.quad;
        if (update != null) {
          _autoStatus = update.status;
          _holdProgress = update.progress;
        } else {
          _autoStatus = uprightDetection != null
              ? AutoCaptureStatus.holding
              : AutoCaptureStatus.searching;
          _holdProgress = 0;
        }
      });

      if (update != null && update.shouldCapture && !_isCapturing) {
        unawaited(_capturePage(fromAutoCapture: true));
      }
    } catch (_) {
      // Ignore transient frame detection errors and keep streaming.
    } finally {
      _detectInFlight = false;
    }
  }

  Future<void> _capturePage({required bool fromAutoCapture}) async {
    final session = _session;
    if (session == null || _isCapturing) return;

    setState(() {
      _isCapturing = true;
      _flashFeedback = true;
    });
    _feedbackTimer?.cancel();
    _feedbackTimer = Timer(const Duration(milliseconds: 160), () {
      if (mounted) {
        setState(() => _flashFeedback = false);
      }
    });

    if (!fromAutoCapture) {
      _tracker.markCaptured(_uprightQuad);
    }

    try {
      final rawPath = await session.takePicture();
      final tempDir = await ref.read(captureTempDirProvider)();
      final importedPath = await createCaptureTempFilePath(
        tempDir,
        prefix: 'scan',
      );
      final engine = ref.read(scanEngineProvider);
      await engine.importImage(
        inputPath: rawPath,
        outputPath: importedPath,
      );
      final detection = await engine.detectDocument(importedPath);
      if (!mounted) return;
      final defaultFilter = ref.read(settingsProvider).defaultFilter;
      final draft = PageDraft(
        sourcePath: importedPath,
        quad: detection?.quad ?? fullQuad,
        filter: defaultFilter,
      );

      if (widget.singleShot) {
        Navigator.of(context).pop<List<PageDraft>>([draft]);
        return;
      }

      setState(() {
        _capturedPages.add(draft);
        _isCapturing = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isCapturing = false);
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.captureCaptureFailed)),
      );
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
    setState(() {
      _autoCapture = !_autoCapture;
      _tracker.reset();
      _autoStatus = AutoCaptureStatus.searching;
      _holdProgress = 0;
    });
  }

  void _finishCapture() {
    if (_capturedPages.isEmpty || _isCapturing) return;
    Navigator.of(context).pop<List<PageDraft>>(
      List<PageDraft>.of(_capturedPages),
    );
  }

  Future<void> _handleClose() async {
    if (_capturedPages.isEmpty) {
      if (mounted) Navigator.of(context).pop<List<PageDraft>>(null);
      return;
    }
    final shouldDiscard = await _confirmDiscard(context);
    if (shouldDiscard && mounted) {
      Navigator.of(context).pop<List<PageDraft>>(null);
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

  String _hintText(AppLocalizations l10n) {
    if (_isCapturing) return l10n.captureHintCapturing;
    if (_autoCapture && _autoStatus == AutoCaptureStatus.holding) {
      return l10n.captureHintHoldStill;
    }
    return l10n.captureHintPoint;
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
    final darkTheme = buildTheme(Brightness.dark);
    return Theme(
      data: darkTheme,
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
              body: Stack(
                fit: StackFit.expand,
                children: [
                  _buildPreviewLayer(context, sw),
                  if (_flashFeedback)
                    IgnorePointer(
                      child: ColoredBox(
                        color: sw.contentOnAccent.withValues(alpha: 0.28),
                      ),
                    ),
                  SafeArea(
                    child: Column(
                      children: [
                        _buildTopBar(context, sw, l10n, textTheme),
                        const SizedBox(height: SwSpace.s12),
                        if (_session != null && _errorKind == null)
                          _buildHintPill(sw, l10n, textTheme),
                        const Spacer(),
                        if (_session != null && _errorKind == null)
                          _buildBottomBar(context, sw, l10n, textTheme),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildPreviewLayer(BuildContext context, SwColors sw) {
    if (_opening) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_errorKind != null || _session == null) {
      return _buildErrorState(context, sw, _errorKind ?? CameraErrorKind.other);
    }

    final session = _session!;
    final contentSize = uprightPreviewSize(
      session.previewSize,
      session.sensorOrientation,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final widgetSize = constraints.biggest;
        return Stack(
          fit: StackFit.expand,
          children: [
            ClipRect(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: contentSize.width,
                  height: contentSize.height,
                  child: session.buildPreview(context),
                ),
              ),
            ),
            if (_uprightQuad != null)
              IgnorePointer(
                child: CustomPaint(
                  size: widgetSize,
                  painter: _LiveQuadOverlayPainter(
                    quad: _uprightQuad!,
                    contentSize: contentSize,
                    strokeColor: sw.scanHighlight,
                    fillColor: sw.scanHighlight.withValues(alpha: 0.14),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    SwColors sw,
    AppLocalizations l10n,
    TextTheme textTheme,
  ) {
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
            _OverlayIconButton(
              icon: _flashIcon(),
              tooltip: _flashTooltip(l10n),
              onPressed: _cycleFlashMode,
            ),
            const SizedBox(width: SwSpace.s8),
            Tooltip(
              message: l10n.captureModeTooltip,
              child: InkWell(
                onTap: _toggleAutoCapture,
                borderRadius: BorderRadius.circular(SwRadius.full),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  padding: const EdgeInsets.symmetric(
                    horizontal: SwSpace.s16,
                    vertical: SwSpace.s8,
                  ),
                  decoration: BoxDecoration(
                    color: _autoCapture ? sw.accentPrimary : sw.overlayScrim,
                    borderRadius: BorderRadius.circular(SwRadius.full),
                    border: Border.all(
                      color: _autoCapture ? sw.accentPrimary : sw.borderDefault,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    _autoCapture ? l10n.captureModeAuto : l10n.captureModeManual,
                    style: textTheme.labelMedium?.copyWith(
                      color: sw.contentOnAccent,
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
  ) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: SwSpace.s16,
          vertical: SwSpace.s8,
        ),
        decoration: BoxDecoration(
          color: sw.overlayScrim,
          borderRadius: BorderRadius.circular(SwRadius.full),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_autoCapture &&
                _autoStatus == AutoCaptureStatus.holding &&
                !_isCapturing) ...[
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  value: _holdProgress > 0 ? _holdProgress : null,
                  strokeWidth: 2,
                  color: sw.scanHighlight,
                ),
              ),
              const SizedBox(width: SwSpace.s8),
            ],
            Text(
              _hintText(l10n),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelMedium?.copyWith(
                color: sw.contentPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar(
    BuildContext context,
    SwColors sw,
    AppLocalizations l10n,
    TextTheme textTheme,
  ) {
    final count = _capturedPages.length;
    final lastPage = count > 0 ? _capturedPages.last : null;

    return Container(
      padding: const EdgeInsets.fromLTRB(
        SwSpace.s20,
        SwSpace.s16,
        SwSpace.s20,
        SwSpace.s24,
      ),
      color: sw.overlayScrim,
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: lastPage == null
                  ? const SizedBox(width: 52, height: 52)
                  : _CapturedThumbnailBadge(
                      imagePath: lastPage.sourcePath,
                      count: count,
                      tooltip: l10n.captureLastPageTooltip(count),
                      onTap: _finishCapture,
                    ),
            ),
          ),
          _ShutterButton(
            tooltip: l10n.captureShutterTooltip,
            disabled: _isCapturing,
            onPressed: () => _capturePage(fromAutoCapture: false),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: widget.singleShot
                  ? const SizedBox.shrink()
                  : FilledButton(
                      onPressed: count > 0 && !_isCapturing
                          ? _finishCapture
                          : null,
                      child: Text(l10n.captureDoneCount(count)),
                    ),
            ),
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

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.all(SwSpace.s24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.cameraOff, size: 48, color: sw.contentSecondary),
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
                      onPressed: _openCamera,
                      child: Text(l10n.commonRetry),
                    ),
                ],
              ),
            ],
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
          child: SizedBox(
            width: 72,
            height: 72,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: disabled
                      ? sw.contentSecondary
                      : sw.contentOnAccent,
                  width: 4,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: disabled
                        ? sw.contentTertiary
                        : sw.contentOnAccent,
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
    final file = File(imagePath);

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
                        child: file.existsSync()
                            ? Image.file(
                                file,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Icon(
                                  LucideIcons.fileText,
                                  color: sw.contentSecondary,
                                  size: 20,
                                ),
                              )
                            : Icon(
                                LucideIcons.fileText,
                                color: sw.contentSecondary,
                                size: 20,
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
  const _LiveQuadOverlayPainter({
    required this.quad,
    required this.contentSize,
    required this.strokeColor,
    required this.fillColor,
  });

  final ScanQuad quad;
  final Size contentSize;
  final Color strokeColor;
  final Color fillColor;

  @override
  void paint(Canvas canvas, Size size) {
    final points = mapUprightQuadToCoverWidget(
      quad,
      contentSize: contentSize,
      widgetSize: size,
    );
    if (points.length != 4) return;

    final path = Path()
      ..moveTo(points[0].dx, points[0].dy)
      ..lineTo(points[1].dx, points[1].dy)
      ..lineTo(points[2].dx, points[2].dy)
      ..lineTo(points[3].dx, points[3].dy)
      ..close();

    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(path, fillPaint);
    canvas.drawPath(path, strokePaint);
  }

  @override
  bool shouldRepaint(_LiveQuadOverlayPainter oldDelegate) =>
      oldDelegate.quad != quad ||
      oldDelegate.contentSize != contentSize ||
      oldDelegate.strokeColor != strokeColor ||
      oldDelegate.fillColor != fillColor;
}
