import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../engine/engine_provider.dart';
import '../../engine/page_draft.dart';
import '../../engine/scan_engine.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/tokens.dart';
import 'capture_temp_dir.dart';
import 'crop_screen.dart';
import 'quad_geometry.dart';

/// Filter options shown in the review filter strip, in spec order.
const List<ScanFilter> kReviewFilters = [
  ScanFilter.original,
  ScanFilter.enhance,
  ScanFilter.lighten,
  ScanFilter.grayscale,
  ScanFilter.blackWhite,
];

/// Callback that opens a single-page retake flow and returns a replacement draft.
typedef RetakePageCallback = Future<PageDraft?> Function(BuildContext context);

/// Multi-page (or single-page) review screen for cropping, rotating, filtering,
/// and adjusting scanned pages before saving.
///
/// Returns the final list of [PageDraft]s when Save is tapped, or `null` when
/// discarded.
class ReviewScreen extends ConsumerStatefulWidget {
  const ReviewScreen({
    super.key,
    required this.initialDrafts,
    this.allowRetake = false,
    this.singlePageMode = false,
    this.onRetake,
  });

  final List<PageDraft> initialDrafts;

  /// Shows the Retake action (camera capture flow only).
  final bool allowRetake;

  /// True when re-editing one existing page (`editPageFlow`).
  final bool singlePageMode;

  /// Called when the user taps Retake.
  final RetakePageCallback? onRetake;

  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends ConsumerState<ReviewScreen> {
  static const int _proxyMaxLongEdge = 1600;
  static const int _previewMaxLongEdge = 1200;
  static const int _thumbMaxLongEdge = 200;
  static const int _maxPreviewCacheEntries = 24;
  static const int _maxThumbCacheEntries = 40;

  late List<PageDraft> _drafts;
  late PageController _pageController;
  int _currentIndex = 0;
  bool _showAdjust = false;

  // Source path -> downscaled 1600px proxy file path.
  final Map<String, Future<String>> _proxyFutures = {};
  final List<String> _createdProxyPaths = [];

  // Rendered preview & thumbnail caches.
  final LinkedHashMap<_RenderCacheKey, Uint8List> _previewCache =
      LinkedHashMap();
  final Set<_RenderCacheKey> _inFlightPreviews = {};
  final LinkedHashMap<_RenderCacheKey, Uint8List> _thumbCache = LinkedHashMap();
  final Set<_RenderCacheKey> _inFlightThumbs = {};

  // Coalesce rapid slider updates so only one render is active per page.
  Timer? _sliderDebounce;

  @override
  void initState() {
    super.initState();
    _drafts = List<PageDraft>.of(widget.initialDrafts);
    _pageController = PageController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _drafts.isEmpty) return;
      _primeCurrentPage();
    });
  }

  @override
  void dispose() {
    _sliderDebounce?.cancel();
    _pageController.dispose();
    for (final path in _createdProxyPaths) {
      unawaited(_deleteQuietly(path));
    }
    super.dispose();
  }

  Future<void> _deleteQuietly(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Best-effort temp cleanup.
    }
  }

  PageDraft get _currentDraft => _drafts[_currentIndex];

  bool get _hasUnsavedChanges {
    if (!widget.singlePageMode) {
      return _drafts.isNotEmpty;
    }
    if (_drafts.length != widget.initialDrafts.length) return true;
    for (var i = 0; i < _drafts.length; i++) {
      if (!_draftsEqual(_drafts[i], widget.initialDrafts[i])) return true;
    }
    return false;
  }

  static bool _draftsEqual(PageDraft a, PageDraft b) =>
      a.sourcePath == b.sourcePath &&
      a.quad == b.quad &&
      a.paper == b.paper &&
      a.rotation == b.rotation &&
      a.filter == b.filter &&
      a.brightness == b.brightness &&
      a.contrast == b.contrast;

  Future<String> _ensureProxy(String sourcePath) {
    return _proxyFutures.putIfAbsent(sourcePath, () async {
      final tempDir = await ref.read(captureTempDirProvider)();
      final proxyPath = await createCaptureTempFilePath(
        tempDir,
        prefix: 'proxy',
      );
      _createdProxyPaths.add(proxyPath);
      final engine = ref.read(scanEngineProvider);
      await engine.importImage(
        inputPath: sourcePath,
        outputPath: proxyPath,
        maxLongEdge: _proxyMaxLongEdge,
      );
      return proxyPath;
    });
  }

  void _primeCurrentPage() {
    if (_drafts.isEmpty) return;
    final draft = _currentDraft;
    unawaited(_ensurePreview(draft));
    unawaited(_ensureFilterThumbnails(draft));
    // Pre-warm neighbours so swiping feels immediate.
    if (_currentIndex + 1 < _drafts.length) {
      unawaited(_ensurePreview(_drafts[_currentIndex + 1]));
    }
    if (_currentIndex - 1 >= 0) {
      unawaited(_ensurePreview(_drafts[_currentIndex - 1]));
    }
  }

  Future<void> _ensurePreview(PageDraft draft) async {
    final recipe = draft.toRecipe(maxLongEdge: _previewMaxLongEdge);
    final key = _RenderCacheKey(draft.sourcePath, recipe);
    if (_previewCache.containsKey(key) || _inFlightPreviews.contains(key)) {
      return;
    }
    _inFlightPreviews.add(key);
    try {
      final proxyPath = await _ensureProxy(draft.sourcePath);
      if (!mounted) return;
      final bytes = await ref
          .read(scanEngineProvider)
          .renderPreview(
            inputPath: proxyPath,
            recipe: recipe,
            maxLongEdge: _previewMaxLongEdge,
          );
      if (!mounted) return;
      _putBounded(_previewCache, key, bytes, _maxPreviewCacheEntries);
      setState(() {});
    } catch (_) {
      // Leave previous preview visible if rendering fails.
    } finally {
      _inFlightPreviews.remove(key);
    }
  }

  Future<void> _ensureFilterThumbnails(PageDraft draft) async {
    for (final filter in kReviewFilters) {
      final thumbDraft = draft.copyWith(filter: filter);
      final recipe = thumbDraft.toRecipe(maxLongEdge: _thumbMaxLongEdge);
      final key = _RenderCacheKey(draft.sourcePath, recipe);
      if (_thumbCache.containsKey(key) || _inFlightThumbs.contains(key)) {
        continue;
      }
      _inFlightThumbs.add(key);
      try {
        final proxyPath = await _ensureProxy(draft.sourcePath);
        if (!mounted) return;
        final bytes = await ref
            .read(scanEngineProvider)
            .renderPreview(
              inputPath: proxyPath,
              recipe: recipe,
              maxLongEdge: _thumbMaxLongEdge,
            );
        if (!mounted) return;
        _putBounded(_thumbCache, key, bytes, _maxThumbCacheEntries);
        setState(() {});
      } catch (_) {
        // Ignore individual thumbnail failures.
      } finally {
        _inFlightThumbs.remove(key);
      }
    }
  }

  static void _putBounded<K, V>(
    LinkedHashMap<K, V> map,
    K key,
    V value,
    int maxEntries,
  ) {
    map.remove(key);
    map[key] = value;
    while (map.length > maxEntries) {
      map.remove(map.keys.first);
    }
  }

  Uint8List? _cachedPreviewFor(PageDraft draft) {
    final exactKey = _RenderCacheKey(
      draft.sourcePath,
      draft.toRecipe(maxLongEdge: _previewMaxLongEdge),
    );
    final exact = _previewCache[exactKey];
    if (exact != null) return exact;
    // Fallback to the latest rendered preview of the same source to avoid flicker.
    for (final entry in _previewCache.entries.toList().reversed) {
      if (entry.key.sourcePath == draft.sourcePath) {
        return entry.value;
      }
    }
    return null;
  }

  Uint8List? _cachedThumbFor(PageDraft draft, ScanFilter filter) {
    final recipe = draft
        .copyWith(filter: filter)
        .toRecipe(maxLongEdge: _thumbMaxLongEdge);
    final key = _RenderCacheKey(draft.sourcePath, recipe);
    return _thumbCache[key];
  }

  void _updateCurrentDraft(
    PageDraft updated, {
    bool refreshThumbs = false,
    bool debouncePreview = false,
  }) {
    setState(() {
      _drafts[_currentIndex] = updated;
    });
    if (debouncePreview) {
      _sliderDebounce?.cancel();
      _sliderDebounce = Timer(const Duration(milliseconds: 60), () {
        if (!mounted || _drafts.isEmpty) return;
        unawaited(_ensurePreview(_currentDraft));
      });
    } else {
      unawaited(_ensurePreview(updated));
    }
    if (refreshThumbs) {
      unawaited(_ensureFilterThumbnails(updated));
    }
  }

  Future<void> _openCrop() async {
    final current = _currentDraft;
    var paper = current.paper;
    final editedQuad = await Navigator.of(context).push<ScanQuad>(
      MaterialPageRoute<ScanQuad>(
        builder: (_) => CropScreen(
          sourcePath: current.sourcePath,
          initialQuad: current.suggestedCrop ?? current.quad,
          initialPaper: paper,
          onPaperConfirmed: (value) => paper = value,
        ),
      ),
    );
    if (!mounted || editedQuad == null) return;
    _updateCurrentDraft(
      current.copyWith(quad: editedQuad, paper: paper),
      refreshThumbs: true,
    );
  }

  void _rotateCurrent() {
    final current = _currentDraft;
    _updateCurrentDraft(
      current.copyWith(rotation: rotateClockwise(current.rotation)),
      refreshThumbs: true,
    );
  }

  void _selectFilter(ScanFilter filter) {
    final current = _currentDraft;
    _updateCurrentDraft(current.copyWith(filter: filter));
  }

  void _applyToAllPages() {
    if (_drafts.length <= 1) return;
    final current = _currentDraft;
    setState(() {
      for (var i = 0; i < _drafts.length; i++) {
        _drafts[i] = _drafts[i].copyWith(
          filter: current.filter,
          brightness: current.brightness,
          contrast: current.contrast,
        );
      }
    });
    _primeCurrentPage();
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.captureApplyAllDone(_drafts.length))),
    );
  }

  Future<void> _retakeCurrent() async {
    final onRetake = widget.onRetake;
    if (onRetake == null) return;
    final replacement = await onRetake(context);
    if (!mounted || replacement == null) return;
    final current = _currentDraft;
    final updated = replacement.copyWith(
      filter: current.filter,
      brightness: current.brightness,
      contrast: current.contrast,
    );
    _updateCurrentDraft(updated, refreshThumbs: true);
  }

  void _deleteCurrent() {
    if (widget.singlePageMode || _drafts.isEmpty) return;
    if (_drafts.length == 1) {
      Navigator.of(context).pop<List<PageDraft>?>(null);
      return;
    }
    setState(() {
      _drafts.removeAt(_currentIndex);
      if (_currentIndex >= _drafts.length) {
        _currentIndex = _drafts.length - 1;
      }
    });
    if (_pageController.hasClients) {
      _pageController.jumpToPage(_currentIndex);
    }
    _primeCurrentPage();
  }

  void _stepPage(int delta) {
    final next = (_currentIndex + delta).clamp(0, _drafts.length - 1);
    if (next == _currentIndex) return;
    unawaited(
      _pageController.animateToPage(
        next,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      ),
    );
  }

  void _save() {
    Navigator.of(context).pop<List<PageDraft>>(List<PageDraft>.of(_drafts));
  }

  Future<void> _handleBack() async {
    if (!_hasUnsavedChanges) {
      if (mounted) Navigator.of(context).pop<List<PageDraft>?>(null);
      return;
    }
    final l10n = AppLocalizations.of(context);
    final discard = await showDialog<bool>(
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
    if (discard == true && mounted) {
      Navigator.of(context).pop<List<PageDraft>?>(null);
    }
  }

  String _filterLabel(AppLocalizations l10n, ScanFilter filter) {
    return switch (filter) {
      ScanFilter.original => l10n.captureFilterOriginal,
      ScanFilter.enhance => l10n.captureFilterEnhance,
      ScanFilter.lighten => l10n.captureFilterLighten,
      ScanFilter.grayscale => l10n.captureFilterGrayscale,
      ScanFilter.blackWhite => l10n.captureFilterBlackWhite,
    };
  }

  @override
  Widget build(BuildContext context) {
    final sw = context.sw;
    final l10n = AppLocalizations.of(context);
    final isWide = MediaQuery.sizeOf(context).width >= SwBreakpoints.expanded;

    return PopScope<List<PageDraft>?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          unawaited(_handleBack());
        }
      },
      child: Scaffold(
        backgroundColor: sw.bgCanvas,
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(LucideIcons.x),
            tooltip: l10n.commonClose,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            onPressed: _handleBack,
          ),
          title: Text(
            widget.singlePageMode
                ? l10n.captureReviewTitle
                : l10n.capturePageCounter(_currentIndex + 1, _drafts.length),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: SwSpace.s12),
              child: FilledButton(
                onPressed: _drafts.isNotEmpty ? _save : null,
                child: Text(l10n.commonSave),
              ),
            ),
          ],
        ),
        body: isWide
            ? _buildWideBody(context, sw, l10n)
            : _buildCompactBody(context, sw, l10n),
      ),
    );
  }

  Widget _cropNotice(AppLocalizations l10n) {
    final review = _currentDraft.cropReview;
    if (review == null) return const SizedBox.shrink();
    return Semantics(
      liveRegion: true,
      child: TextButton.icon(
        onPressed: _openCrop,
        icon: Icon(
          review == CropReview.automatic
              ? LucideIcons.crop
              : LucideIcons.scanLine,
          size: 18,
        ),
        label: Text(switch (review) {
          CropReview.automatic => l10n.captureAutoCropped,
          CropReview.inferred => l10n.captureCheckEdges,
          CropReview.fullImage when _currentDraft.suggestedCrop != null =>
            l10n.captureSetProportions,
          CropReview.fullImage => l10n.captureFullImage,
        }, textAlign: TextAlign.center),
      ),
    );
  }

  Widget _buildCompactBody(
    BuildContext context,
    SwColors sw,
    AppLocalizations l10n,
  ) {
    return Column(
      children: [
        Expanded(child: _buildPagePager(context, sw, l10n, showArrows: false)),
        _cropNotice(l10n),
        Container(
          decoration: BoxDecoration(
            color: sw.bgSurface,
            border: Border(top: BorderSide(color: sw.borderSubtle)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_showAdjust) _buildAdjustSliders(context, sw, l10n),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    SwSpace.s12,
                    SwSpace.s12,
                    SwSpace.s12,
                    SwSpace.s4,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildFilterStripHorizontal(context, sw, l10n),
                      if (!widget.singlePageMode && _drafts.length > 1)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: _applyToAllPages,
                            child: Text(l10n.captureApplyAll),
                          ),
                        ),
                    ],
                  ),
                ),
                Divider(color: sw.borderSubtle, height: 1),
                _buildActionBar(context, sw, l10n, includeAdjust: true),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWideBody(
    BuildContext context,
    SwColors sw,
    AppLocalizations l10n,
  ) {
    return Row(
      children: [
        Expanded(
          child: Column(
            children: [
              Expanded(
                child: _buildPagePager(context, sw, l10n, showArrows: true),
              ),
              _cropNotice(l10n),
              Container(
                decoration: BoxDecoration(
                  color: sw.bgSurface,
                  border: Border(top: BorderSide(color: sw.borderSubtle)),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: _buildActionBar(
                      context,
                      sw,
                      l10n,
                      includeAdjust: false,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Container(
          width: 340,
          decoration: BoxDecoration(
            color: sw.bgSurface,
            border: Border(left: BorderSide(color: sw.borderSubtle)),
          ),
          child: ListView(
            padding: const EdgeInsets.all(SwSpace.s16),
            children: [
              _buildFilterGridWide(context, sw, l10n),
              if (!widget.singlePageMode && _drafts.length > 1) ...[
                const SizedBox(height: SwSpace.s12),
                OutlinedButton(
                  onPressed: _applyToAllPages,
                  child: Text(l10n.captureApplyAll),
                ),
              ],
              const SizedBox(height: SwSpace.s16),
              Divider(color: sw.borderSubtle, height: 1),
              const SizedBox(height: SwSpace.s12),
              _buildAdjustSliders(context, sw, l10n),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPagePager(
    BuildContext context,
    SwColors sw,
    AppLocalizations l10n, {
    required bool showArrows,
  }) {
    final pager = PageView.builder(
      controller: _pageController,
      itemCount: _drafts.length,
      onPageChanged: (index) {
        setState(() => _currentIndex = index);
        _primeCurrentPage();
      },
      itemBuilder: (context, index) {
        final draft = _drafts[index];
        final previewBytes = _cachedPreviewFor(draft);
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(SwSpace.s16),
            child: AspectRatio(
              aspectRatio: 3 / 4,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: sw.bgSurface,
                  borderRadius: BorderRadius.circular(SwRadius.md),
                  border: Border.all(color: sw.borderSubtle),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(SwRadius.md),
                  child: previewBytes != null
                      ? Image.memory(
                          previewBytes,
                          fit: BoxFit.contain,
                          gaplessPlayback: true,
                        )
                      : Center(
                          child: SizedBox(
                            width: 28,
                            height: 28,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: sw.accentPrimary,
                            ),
                          ),
                        ),
                ),
              ),
            ),
          ),
        );
      },
    );

    if (!showArrows || _drafts.length <= 1) {
      return pager;
    }

    return Stack(
      children: [
        pager,
        Positioned(
          left: SwSpace.s16,
          top: 0,
          bottom: 0,
          child: Center(
            child: IconButton.filledTonal(
              tooltip: l10n.capturePreviousPage,
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              onPressed: _currentIndex > 0 ? () => _stepPage(-1) : null,
              icon: const Icon(LucideIcons.chevronLeft),
            ),
          ),
        ),
        Positioned(
          right: SwSpace.s16,
          top: 0,
          bottom: 0,
          child: Center(
            child: IconButton.filledTonal(
              tooltip: l10n.captureNextPage,
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              onPressed: _currentIndex < _drafts.length - 1
                  ? () => _stepPage(1)
                  : null,
              icon: const Icon(LucideIcons.chevronRight),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFilterStripHorizontal(
    BuildContext context,
    SwColors sw,
    AppLocalizations l10n,
  ) {
    final current = _currentDraft;
    return SizedBox(
      height: 88,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: kReviewFilters.length,
        separatorBuilder: (_, _) => const SizedBox(width: SwSpace.s8),
        itemBuilder: (context, index) {
          final filter = kReviewFilters[index];
          return _FilterThumbnailTile(
            label: _filterLabel(l10n, filter),
            bytes: _cachedThumbFor(current, filter),
            selected: current.filter == filter,
            onTap: () => _selectFilter(filter),
          );
        },
      ),
    );
  }

  Widget _buildFilterGridWide(
    BuildContext context,
    SwColors sw,
    AppLocalizations l10n,
  ) {
    final current = _currentDraft;
    return Wrap(
      spacing: SwSpace.s12,
      runSpacing: SwSpace.s12,
      children: [
        for (final filter in kReviewFilters)
          _FilterThumbnailTile(
            label: _filterLabel(l10n, filter),
            bytes: _cachedThumbFor(current, filter),
            selected: current.filter == filter,
            onTap: () => _selectFilter(filter),
          ),
      ],
    );
  }

  Widget _buildAdjustSliders(
    BuildContext context,
    SwColors sw,
    AppLocalizations l10n,
  ) {
    final current = _currentDraft;
    final textTheme = Theme.of(context).textTheme;
    final hasAdjustment = current.brightness != 0 || current.contrast != 0;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: SwSpace.s16,
        vertical: SwSpace.s8,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(LucideIcons.sun, size: 16, color: sw.contentSecondary),
              const SizedBox(width: SwSpace.s8),
              SizedBox(
                width: 68,
                child: Text(
                  l10n.captureBrightness,
                  style: textTheme.labelMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Expanded(
                child: Semantics(
                  label: l10n.captureBrightness,
                  child: Slider(
                    value: current.brightness.clamp(-1.0, 1.0),
                    min: -1.0,
                    max: 1.0,
                    onChanged: (value) => _updateCurrentDraft(
                      current.copyWith(brightness: value),
                      debouncePreview: true,
                    ),
                  ),
                ),
              ),
            ],
          ),
          Row(
            children: [
              Icon(LucideIcons.contrast, size: 16, color: sw.contentSecondary),
              const SizedBox(width: SwSpace.s8),
              SizedBox(
                width: 68,
                child: Text(
                  l10n.captureContrast,
                  style: textTheme.labelMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Expanded(
                child: Semantics(
                  label: l10n.captureContrast,
                  child: Slider(
                    value: current.contrast.clamp(-1.0, 1.0),
                    min: -1.0,
                    max: 1.0,
                    onChanged: (value) => _updateCurrentDraft(
                      current.copyWith(contrast: value),
                      debouncePreview: true,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (hasAdjustment)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => _updateCurrentDraft(
                  current.copyWith(brightness: 0, contrast: 0),
                ),
                child: Text(l10n.captureResetAdjust),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildActionBar(
    BuildContext context,
    SwColors sw,
    AppLocalizations l10n, {
    required bool includeAdjust,
  }) {
    final actions = <Widget>[
      _ReviewActionButton(
        icon: LucideIcons.crop,
        label: l10n.captureActionCrop,
        onPressed: _openCrop,
      ),
      _ReviewActionButton(
        icon: LucideIcons.rotateCw,
        label: l10n.captureActionRotate,
        onPressed: _rotateCurrent,
      ),
      if (includeAdjust)
        _ReviewActionButton(
          icon: LucideIcons.slidersHorizontal,
          label: l10n.captureActionAdjust,
          active: _showAdjust,
          onPressed: () => setState(() => _showAdjust = !_showAdjust),
        ),
      if (widget.allowRetake && widget.onRetake != null)
        _ReviewActionButton(
          icon: LucideIcons.camera,
          label: l10n.captureActionRetake,
          onPressed: _retakeCurrent,
        ),
      if (!widget.singlePageMode)
        _ReviewActionButton(
          icon: LucideIcons.trash2,
          label: l10n.captureActionDelete,
          destructive: true,
          onPressed: _deleteCurrent,
        ),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: SwSpace.s8,
        vertical: SwSpace.s8,
      ),
      child: Row(
        children: [for (final action in actions) Expanded(child: action)],
      ),
    );
  }
}

class _FilterThumbnailTile extends StatelessWidget {
  const _FilterThumbnailTile({
    required this.label,
    required this.bytes,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Uint8List? bytes;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final sw = context.sw;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(SwRadius.sm),
          child: SizedBox(
            width: 68,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 56,
                  height: 60,
                  decoration: BoxDecoration(
                    color: sw.bgSunken,
                    borderRadius: BorderRadius.circular(SwRadius.sm),
                    border: Border.all(
                      color: selected ? sw.accentPrimary : sw.borderDefault,
                      width: selected ? 2.5 : 1.0,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: bytes != null
                      ? Image.memory(
                          bytes!,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                        )
                      : Icon(
                          LucideIcons.image,
                          size: 18,
                          color: sw.contentTertiary,
                        ),
                ),
                const SizedBox(height: SwSpace.s4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelSmall?.copyWith(
                    color: selected ? sw.contentAccent : sw.contentSecondary,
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

class _ReviewActionButton extends StatelessWidget {
  const _ReviewActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.active = false,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool active;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final sw = context.sw;
    final textTheme = Theme.of(context).textTheme;
    final color = destructive
        ? sw.statusDanger
        : (active ? sw.contentAccent : sw.contentPrimary);

    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        selected: active,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(SwRadius.md),
          child: Container(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 48),
            padding: const EdgeInsets.symmetric(
              horizontal: SwSpace.s4,
              vertical: SwSpace.s4,
            ),
            decoration: active
                ? BoxDecoration(
                    color: sw.accentContainer,
                    borderRadius: BorderRadius.circular(SwRadius.md),
                  )
                : null,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20, color: color),
                const SizedBox(height: SwSpace.s2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: textTheme.labelSmall?.copyWith(color: color),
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

class _RenderCacheKey {
  const _RenderCacheKey(this.sourcePath, this.recipe);

  final String sourcePath;
  final PageRecipe recipe;

  @override
  int get hashCode => Object.hash(sourcePath, recipe);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _RenderCacheKey &&
          sourcePath == other.sourcePath &&
          recipe == other.recipe;
}
