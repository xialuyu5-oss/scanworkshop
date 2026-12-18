import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../engine/engine_provider.dart';
import '../../engine/page_draft.dart';
import '../../engine/scan_engine.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/tokens.dart';
import 'page_crop.dart';
import 'quad_geometry.dart';

/// Interactive perspective-crop screen for one page source image.
///
/// Displays the source image fitted in the viewport with dimmed surround,
/// four corner handles and four edge handles (touch targets >= 44 px), a live
/// magnifier while dragging, mouse support, and arrow-key nudging of the last
/// touched handle. Returns the edited [ScanQuad] on Done, or `null` on Cancel.
class CropScreen extends ConsumerStatefulWidget {
  const CropScreen({
    super.key,
    required this.sourcePath,
    required this.initialQuad,
    this.initialPaper = CropPaper.auto,
    this.onPaperConfirmed,
  });

  final String sourcePath;
  final ScanQuad initialQuad;
  final CropPaper initialPaper;
  final ValueChanged<CropPaper>? onPaperConfirmed;

  @override
  ConsumerState<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends ConsumerState<CropScreen> {
  static const double _canvasPadding = 28;
  static const double _handleTouchSize = 48;
  static const double _arrowNudgeStep = 0.005;
  static const double _arrowShiftNudgeStep = 0.02;

  late ScanQuad _quad;
  late CropPaper _paper = widget.initialPaper;
  CropHandle _activeHandle = CropHandle.tl;
  CropHandle? _draggingHandle;
  bool _detecting = false;
  int _selectionRevision = 0;

  ui.Image? _decodedImage;
  Size _imageSize = const Size(3, 4);
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _quad = isValidCropQuad(widget.initialQuad)
        ? widget.initialQuad
        : clampQuad(widget.initialQuad);
    if (!isValidCropQuad(_quad)) {
      _quad = fullQuad;
    }
    unawaited(_loadSourceImage());
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _decodedImage?.dispose();
    super.dispose();
  }

  Future<void> _loadSourceImage() async {
    try {
      final file = File(widget.sourcePath);
      if (!await file.exists()) return;
      final bytes = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      _decodedImage?.dispose();
      setState(() {
        _decodedImage = frame.image;
        _imageSize = Size(
          frame.image.width.toDouble(),
          frame.image.height.toDouble(),
        );
      });
    } catch (_) {
      // Keep fallback aspect ratio when the image cannot be decoded.
    }
  }

  Future<void> _runAutoDetect() async {
    if (_detecting) return;
    final revision = _selectionRevision;
    setState(() => _detecting = true);
    try {
      final draft = await draftFromStill(
        ref.read(scanEngineProvider),
        widget.sourcePath,
        ScanFilter.original,
      );
      if (!mounted || revision != _selectionRevision) return;
      final candidate = draft.suggestedCrop ?? draft.quad;
      if (candidate != fullQuad) {
        setState(() => _quad = candidate);
      } else {
        final l10n = AppLocalizations.of(context);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.captureCropNoDocument)));
      }
    } finally {
      if (mounted) {
        setState(() => _detecting = false);
      }
    }
  }

  void _selectWholePage() {
    setState(() {
      _selectionRevision++;
      _quad = fullQuad;
      _paper = CropPaper.auto;
    });
  }

  Future<void> _confirmCrop() async {
    // The user's selection takes priority over any pending redetection.
    _selectionRevision++;
    if (_paper == CropPaper.auto && hasAmbiguousAspect(_quad)) {
      final l10n = AppLocalizations.of(context);
      final useEstimate = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          content: Text(l10n.captureRatioWarning),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.captureUseEstimate),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.captureBackToCrop),
            ),
          ],
        ),
      );
      if (!mounted || useEstimate != true) return;
    }
    widget.onPaperConfirmed?.call(_paper);
    Navigator.of(context).pop<ScanQuad>(_quad);
  }

  void _onHandlePanStart(CropHandle handle) {
    _focusNode.requestFocus();
    setState(() {
      _selectionRevision++;
      _activeHandle = handle;
      _draggingHandle = handle;
    });
  }

  void _onHandlePanUpdate(
    CropHandle handle,
    Offset pixelDelta,
    Rect imageRect,
  ) {
    if (imageRect.width <= 0 || imageRect.height <= 0) return;
    final normalisedDelta = Offset(
      pixelDelta.dx / imageRect.width,
      pixelDelta.dy / imageRect.height,
    );
    final updated = moveCropHandle(_quad, handle, normalisedDelta);
    if (updated != _quad) {
      setState(() => _quad = updated);
    }
  }

  void _onHandlePanEnd() {
    if (_draggingHandle != null) {
      setState(() => _draggingHandle = null);
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    if (event.logicalKey == LogicalKeyboardKey.tab) {
      final values = CropHandle.values;
      final reverse = HardwareKeyboard.instance.isShiftPressed;
      final nextIndex =
          (_activeHandle.index + (reverse ? -1 : 1) + values.length) %
          values.length;
      setState(() => _activeHandle = values[nextIndex]);
      return KeyEventResult.handled;
    }

    final step = HardwareKeyboard.instance.isShiftPressed
        ? _arrowShiftNudgeStep
        : _arrowNudgeStep;

    final Offset? delta = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => Offset(0, -step),
      LogicalKeyboardKey.arrowDown => Offset(0, step),
      LogicalKeyboardKey.arrowLeft => Offset(-step, 0),
      LogicalKeyboardKey.arrowRight => Offset(step, 0),
      _ => null,
    };

    if (delta == null) return KeyEventResult.ignored;

    final updated = moveCropHandle(_quad, _activeHandle, delta);
    if (updated != _quad) {
      _selectionRevision++;
      setState(() => _quad = updated);
    }
    return KeyEventResult.handled;
  }

  String _handleLabel(AppLocalizations l10n, CropHandle handle) {
    return switch (handle) {
      CropHandle.tl => l10n.captureCropCornerTl,
      CropHandle.tr => l10n.captureCropCornerTr,
      CropHandle.br => l10n.captureCropCornerBr,
      CropHandle.bl => l10n.captureCropCornerBl,
      CropHandle.top => l10n.captureCropEdgeTop,
      CropHandle.right => l10n.captureCropEdgeRight,
      CropHandle.bottom => l10n.captureCropEdgeBottom,
      CropHandle.left => l10n.captureCropEdgeLeft,
    };
  }

  double _edgeAngle(CropHandle handle, Rect imageRect) {
    final (a, b) = switch (handle) {
      CropHandle.top => (_quad.tl, _quad.tr),
      CropHandle.right => (_quad.tr, _quad.br),
      CropHandle.bottom => (_quad.br, _quad.bl),
      CropHandle.left => (_quad.bl, _quad.tl),
      _ => (_quad.tl, _quad.tr),
    };
    final pa = normalisedToWidget(a, imageRect);
    final pb = normalisedToWidget(b, imageRect);
    return math.atan2(pb.dy - pa.dy, pb.dx - pa.dx);
  }

  @override
  Widget build(BuildContext context) {
    final sw = context.sw;
    final l10n = AppLocalizations.of(context);
    final size = MediaQuery.sizeOf(context);
    final beside =
        size.width > size.height && size.height < SwBreakpoints.medium;
    final usableWidth = size.width - MediaQuery.paddingOf(context).horizontal;

    return Scaffold(
      backgroundColor: sw.bgCanvas,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(LucideIcons.x),
          tooltip: l10n.commonCancel,
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          onPressed: () => Navigator.of(context).pop<ScanQuad?>(null),
        ),
        title: Text(l10n.captureCropTitle),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: SwSpace.s12),
            child: FilledButton(
              onPressed: _confirmCrop,
              child: Text(l10n.commonDone),
            ),
          ),
        ],
      ),
      body: Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _handleKeyEvent,
        // A wrapped bottom bar on short displays stacks the corner and edge
        // hit targets on top of one another. Give the photo the full height.
        child: SafeArea(
          top: false,
          child: Flex(
            direction: beside ? Axis.horizontal : Axis.vertical,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final canvasSize = constraints.biggest;
                    final bounds = Rect.fromLTWH(
                      _canvasPadding,
                      _canvasPadding,
                      math.max(1.0, canvasSize.width - _canvasPadding * 2),
                      math.max(1.0, canvasSize.height - _canvasPadding * 2),
                    );
                    final imageRect = computeFittedImageRect(
                      imageSize: _imageSize,
                      bounds: bounds,
                    );

                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        Positioned.fromRect(
                          rect: imageRect,
                          child: RepaintBoundary(child: _buildSourceImage(sw)),
                        ),
                        IgnorePointer(
                          child: CustomPaint(
                            size: canvasSize,
                            painter: _CropOverlayPainter(
                              quad: _quad,
                              imageRect: imageRect,
                              scrimColor: sw.overlayScrim,
                              accentColor: sw.accentPrimary,
                              gridColor: sw.contentOnAccent.withValues(
                                alpha: _draggingHandle != null ? 0.35 : 0.0,
                              ),
                            ),
                          ),
                        ),
                        for (final handle in CropHandle.values)
                          _buildHandleWidget(
                            handle: handle,
                            imageRect: imageRect,
                            sw: sw,
                            l10n: l10n,
                          ),
                        if (_draggingHandle != null)
                          _buildMagnifier(
                            handle: _draggingHandle!,
                            imageRect: imageRect,
                            canvasSize: canvasSize,
                            sw: sw,
                          ),
                      ],
                    );
                  },
                ),
              ),
              Container(
                width: beside ? math.min(360, usableWidth / 2) : null,
                constraints: beside
                    ? null
                    : BoxConstraints(maxHeight: size.height * .46),
                decoration: BoxDecoration(
                  color: sw.bgSurface,
                  border: beside
                      ? Border(left: BorderSide(color: sw.borderSubtle))
                      : Border(top: BorderSide(color: sw.borderSubtle)),
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: SwSpace.s16,
                    vertical: SwSpace.s12,
                  ),
                  child: _buildControls(l10n),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSourceImage(SwColors sw) {
    if (_decodedImage != null) {
      return RawImage(image: _decodedImage, fit: BoxFit.fill);
    }
    // The same asynchronous decode supplies both the canvas and its magnifier.
    return ColoredBox(color: sw.bgSunken);
  }

  Widget _buildHandleWidget({
    required CropHandle handle,
    required Rect imageRect,
    required SwColors sw,
    required AppLocalizations l10n,
  }) {
    final pos = normalisedToWidget(
      cropHandlePosition(_quad, handle),
      imageRect,
    );
    final isCorner =
        handle == CropHandle.tl ||
        handle == CropHandle.tr ||
        handle == CropHandle.br ||
        handle == CropHandle.bl;
    final isSelected = _activeHandle == handle;
    final isDragging = _draggingHandle == handle;

    final label = _handleLabel(l10n, handle);

    Widget visual;
    if (isCorner) {
      final diameter = isDragging ? 24.0 : (isSelected ? 22.0 : 18.0);
      visual = Container(
        width: diameter,
        height: diameter,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isSelected ? sw.accentPrimary : sw.bgSurface,
          border: Border.all(
            color: isSelected ? sw.contentOnAccent : sw.accentPrimary,
            width: 3,
          ),
        ),
      );
    } else {
      final angle = _edgeAngle(handle, imageRect);
      visual = Transform.rotate(
        angle: angle,
        child: Container(
          width: isDragging ? 28 : 24,
          height: isDragging ? 10 : 8,
          decoration: BoxDecoration(
            color: isSelected ? sw.accentPrimary : sw.bgSurface,
            borderRadius: BorderRadius.circular(SwRadius.full),
            border: Border.all(
              color: isSelected ? sw.contentOnAccent : sw.accentPrimary,
              width: 2,
            ),
          ),
        ),
      );
    }

    return Positioned(
      key: ValueKey<String>('crop_handle_${handle.name}'),
      left: pos.dx - _handleTouchSize * 0.5,
      top: pos.dy - _handleTouchSize * 0.5,
      width: _handleTouchSize,
      height: _handleTouchSize,
      child: Semantics(
        label: label,
        button: true,
        selected: isSelected,
        child: Tooltip(
          message: label,
          child: MouseRegion(
            cursor: isDragging
                ? SystemMouseCursors.grabbing
                : SystemMouseCursors.grab,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onTapDown: (_) {
                _focusNode.requestFocus();
                setState(() => _activeHandle = handle);
              },
              onPanStart: (_) => _onHandlePanStart(handle),
              onPanUpdate: (details) =>
                  _onHandlePanUpdate(handle, details.delta, imageRect),
              onPanEnd: (_) => _onHandlePanEnd(),
              onPanCancel: _onHandlePanEnd,
              child: Center(child: visual),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMagnifier({
    required CropHandle handle,
    required Rect imageRect,
    required Size canvasSize,
    required SwColors sw,
  }) {
    final focusPoint = cropHandlePosition(_quad, handle);
    final handlePos = normalisedToWidget(focusPoint, imageRect);
    final diameter = math.min(
      112.0,
      math.max(76.0, canvasSize.shortestSide * 0.28),
    );

    // Place the magnifier in the top-left corner unless the finger is near there.
    final fingerInTopLeft =
        handlePos.dx < canvasSize.width * 0.5 &&
        handlePos.dy < canvasSize.height * 0.5;
    final left = fingerInTopLeft
        ? canvasSize.width - diameter - SwSpace.s16
        : SwSpace.s16;

    return Positioned(
      key: const ValueKey<String>('crop_magnifier'),
      left: left,
      top: SwSpace.s16,
      width: diameter,
      height: diameter,
      child: IgnorePointer(
        child: CustomPaint(
          painter: _MagnifierPainter(
            image: _decodedImage,
            focusPoint: focusPoint,
            quad: _quad,
            backgroundColor: sw.bgCanvas,
            accentColor: sw.accentPrimary,
            crosshairHaloColor: sw.bgSurface,
          ),
        ),
      ),
    );
  }

  Widget _buildControls(AppLocalizations l10n) {
    return Wrap(
      spacing: SwSpace.s12,
      runSpacing: SwSpace.s8,
      alignment: WrapAlignment.center,
      children: [
        SizedBox(
          width: 328,
          child: DropdownButton<CropPaper>(
            value: _paper,
            isExpanded: true,
            itemHeight: null,
            // Keep the corners the user saw when opening the ratio menu.
            onTap: () => _selectionRevision++,
            items: [
              for (final paper in CropPaper.values)
                DropdownMenuItem(
                  value: paper,
                  child: Text(switch (paper) {
                    CropPaper.auto => l10n.captureRatioAuto,
                    CropPaper.a4Portrait => l10n.captureRatioA4Portrait,
                    CropPaper.a4Landscape => l10n.captureRatioA4Landscape,
                    CropPaper.letterPortrait => l10n.captureRatioLetterPortrait,
                    CropPaper.letterLandscape =>
                      l10n.captureRatioLetterLandscape,
                    CropPaper.id1Portrait => l10n.captureRatioId1Portrait,
                    CropPaper.id1Landscape => l10n.captureRatioId1Landscape,
                  }),
                ),
            ],
            onChanged: (value) => setState(() => _paper = value ?? _paper),
          ),
        ),
        OutlinedButton.icon(
          onPressed: _detecting ? null : _runAutoDetect,
          icon: _detecting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(LucideIcons.scan, size: 18),
          label: Text(l10n.captureCropAuto),
        ),
        OutlinedButton.icon(
          onPressed: _selectWholePage,
          icon: const Icon(LucideIcons.maximize2, size: 18),
          label: Text(l10n.captureCropWhole),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop<ScanQuad?>(null),
          child: Text(l10n.commonCancel),
        ),
      ],
    );
  }
}

class _CropOverlayPainter extends CustomPainter {
  const _CropOverlayPainter({
    required this.quad,
    required this.imageRect,
    required this.scrimColor,
    required this.accentColor,
    required this.gridColor,
  });

  final ScanQuad quad;
  final Rect imageRect;
  final Color scrimColor;
  final Color accentColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final tl = normalisedToWidget(quad.tl, imageRect);
    final tr = normalisedToWidget(quad.tr, imageRect);
    final br = normalisedToWidget(quad.br, imageRect);
    final bl = normalisedToWidget(quad.bl, imageRect);

    final quadPath = Path()
      ..moveTo(tl.dx, tl.dy)
      ..lineTo(tr.dx, tr.dy)
      ..lineTo(br.dx, br.dy)
      ..lineTo(bl.dx, bl.dy)
      ..close();

    final dimPath = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(imageRect)
      ..addPath(quadPath, Offset.zero);

    canvas.drawPath(
      dimPath,
      Paint()
        ..color = scrimColor
        ..style = PaintingStyle.fill,
    );

    if (gridColor.a > 0) {
      final gridPaint = Paint()
        ..color = gridColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0;
      for (final t in const [1 / 3, 2 / 3]) {
        final top = Offset.lerp(tl, tr, t)!;
        final bottom = Offset.lerp(bl, br, t)!;
        final left = Offset.lerp(tl, bl, t)!;
        final right = Offset.lerp(tr, br, t)!;
        canvas.drawLine(top, bottom, gridPaint);
        canvas.drawLine(left, right, gridPaint);
      }
    }

    canvas.drawPath(
      quadPath,
      Paint()
        ..color = accentColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CropOverlayPainter oldDelegate) =>
      oldDelegate.quad != quad ||
      oldDelegate.imageRect != imageRect ||
      oldDelegate.scrimColor != scrimColor ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.gridColor != gridColor;
}

class _MagnifierPainter extends CustomPainter {
  const _MagnifierPainter({
    required this.image,
    required this.focusPoint,
    required this.quad,
    required this.backgroundColor,
    required this.accentColor,
    required this.crosshairHaloColor,
  });

  final ui.Image? image;
  final ScanPoint focusPoint;
  final ScanQuad quad;
  final Color backgroundColor;
  final Color accentColor;
  final Color crosshairHaloColor;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide * 0.5;
    final center = Offset(size.width * 0.5, size.height * 0.5);
    final clipPath = Path()
      ..addOval(Rect.fromCircle(center: center, radius: radius));

    canvas.save();
    canvas.clipPath(clipPath);
    canvas.drawRect(Offset.zero & size, Paint()..color = backgroundColor);

    final img = image;
    // Show a normalised window of span 0.24 around the dragged point (~2.5-3x zoom).
    const double viewSpanNorm = 0.24;
    if (img != null && img.width > 0 && img.height > 0) {
      final imgW = img.width.toDouble();
      final imgH = img.height.toDouble();
      final minDim = math.min(imgW, imgH);
      final srcSpan = math.max(1.0, minDim * viewSpanNorm);
      final focusX = focusPoint.x * imgW;
      final focusY = focusPoint.y * imgH;

      final fullSrc = Rect.fromCenter(
        center: Offset(focusX, focusY),
        width: srcSpan,
        height: srcSpan,
      );
      final imageBounds = Rect.fromLTWH(0, 0, imgW, imgH);
      final clippedSrc = fullSrc.intersect(imageBounds);

      if (!clippedSrc.isEmpty) {
        final scaleX = size.width / fullSrc.width;
        final scaleY = size.height / fullSrc.height;
        final dst = Rect.fromLTWH(
          (clippedSrc.left - fullSrc.left) * scaleX,
          (clippedSrc.top - fullSrc.top) * scaleY,
          clippedSrc.width * scaleX,
          clippedSrc.height * scaleY,
        );
        canvas.drawImageRect(
          img,
          clippedSrc,
          dst,
          Paint()..filterQuality = FilterQuality.medium,
        );
      }

      Offset mapQuadPoint(ScanPoint p) => Offset(
        (p.x * imgW - fullSrc.left) * (size.width / fullSrc.width),
        (p.y * imgH - fullSrc.top) * (size.height / fullSrc.height),
      );

      final zoomedQuad = Path()
        ..moveTo(mapQuadPoint(quad.tl).dx, mapQuadPoint(quad.tl).dy)
        ..lineTo(mapQuadPoint(quad.tr).dx, mapQuadPoint(quad.tr).dy)
        ..lineTo(mapQuadPoint(quad.br).dx, mapQuadPoint(quad.br).dy)
        ..lineTo(mapQuadPoint(quad.bl).dx, mapQuadPoint(quad.bl).dy)
        ..close();

      canvas.drawPath(
        zoomedQuad,
        Paint()
          ..color = accentColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }

    // Center crosshair.
    const arm = 12.0;
    final haloPaint = Paint()
      ..color = crosshairHaloColor
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    final crossPaint = Paint()
      ..color = accentColor
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    for (final paint in [haloPaint, crossPaint]) {
      canvas.drawLine(
        Offset(center.dx - arm, center.dy),
        Offset(center.dx + arm, center.dy),
        paint,
      );
      canvas.drawLine(
        Offset(center.dx, center.dy - arm),
        Offset(center.dx, center.dy + arm),
        paint,
      );
    }
    canvas.restore();

    canvas.drawCircle(
      center,
      radius - 1.5,
      Paint()
        ..color = accentColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0,
    );
  }

  @override
  bool shouldRepaint(_MagnifierPainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.focusPoint != focusPoint ||
      oldDelegate.quad != quad ||
      oldDelegate.backgroundColor != backgroundColor ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.crosshairHaloColor != crosshairHaloColor;
}
