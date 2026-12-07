import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/document_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/tokens.dart';
import '../ocr/ocr_entry.dart';
import 'document_actions.dart';

/// Full-screen zoomable viewer for one page of a document, with rotate, edit,
/// and delete controls.
class PageViewerScreen extends ConsumerStatefulWidget {
  const PageViewerScreen({
    super.key,
    required this.documentId,
    required this.pageId,
  });

  final int documentId;
  final int pageId;

  @override
  ConsumerState<PageViewerScreen> createState() => _PageViewerScreenState();
}

class _PageViewerScreenState extends ConsumerState<PageViewerScreen> {
  late int _currentPageId;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _currentPageId = widget.pageId;
  }

  @override
  void didUpdateWidget(covariant PageViewerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageId != widget.pageId) {
      _currentPageId = widget.pageId;
    }
  }

  Future<void> _runBusy(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.sw;
    final docAsync = ref.watch(documentDetailProvider(widget.documentId));

    return docAsync.when(
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(l10n.commonErrorGeneric)),
      ),
      data: (doc) {
        if (doc == null || doc.pages.isEmpty) {
          return Scaffold(
            appBar: AppBar(
              leading: IconButton(
                tooltip: l10n.commonBack,
                constraints:
                    const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: const Icon(LucideIcons.arrowLeft),
                onPressed: () => context.canPop()
                    ? context.pop()
                    : context.go('/doc/${widget.documentId}'),
              ),
            ),
            body: Center(child: Text(l10n.documentNotFound)),
          );
        }

        final idx = doc.pages.indexWhere((p) => p.id == _currentPageId);
        final safeIndex = idx >= 0 ? idx : 0;
        final page = doc.pages[safeIndex];
        final pageNumber = safeIndex + 1;

        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              tooltip: l10n.commonBack,
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              icon: const Icon(LucideIcons.arrowLeft),
              onPressed: () => context.canPop()
                  ? context.pop()
                  : context.go('/doc/${doc.id}'),
            ),
            title: Text(
              '${l10n.documentPageNumber(pageNumber)} / ${doc.pages.length}',
            ),
            actions: [
              if (safeIndex > 0)
                IconButton(
                  tooltip: l10n.commonBack,
                  constraints:
                      const BoxConstraints(minWidth: 44, minHeight: 44),
                  icon: const Icon(LucideIcons.chevronLeft),
                  onPressed: () => setState(
                    () => _currentPageId = doc.pages[safeIndex - 1].id,
                  ),
                ),
              if (safeIndex < doc.pages.length - 1)
                IconButton(
                  tooltip: l10n.commonNext,
                  constraints:
                      const BoxConstraints(minWidth: 44, minHeight: 44),
                  icon: const Icon(LucideIcons.chevronRight),
                  onPressed: () => setState(
                    () => _currentPageId = doc.pages[safeIndex + 1].id,
                  ),
                ),
              IconButton(
                tooltip: l10n.documentText,
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: const Icon(LucideIcons.fileText),
                onPressed: () => openOcrText(
                  context,
                  documentId: doc.id,
                  pageId: page.id,
                ),
              ),
            ],
          ),
          body: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  minScale: 0.5,
                  maxScale: 5.0,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(SwSpace.s16),
                      child: PageImageBox(
                        path: page.pagePath,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                ),
              ),
              if (_busy)
                const Center(child: CircularProgressIndicator()),
            ],
          ),
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              color: c.bgSurface,
              border: Border(top: BorderSide(color: c.borderSubtle)),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: SwSpace.s16,
                  vertical: SwSpace.s8,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _ViewerActionButton(
                      icon: LucideIcons.rotateCw,
                      label: l10n.documentRotate,
                      onPressed: _busy
                          ? null
                          : () => _runBusy(
                                () => rotatePageClockwise(
                                  context,
                                  ref.read(documentRepositoryProvider),
                                  page,
                                ),
                              ),
                    ),
                    _ViewerActionButton(
                      icon: LucideIcons.slidersHorizontal,
                      label: l10n.documentEdit,
                      onPressed: _busy
                          ? null
                          : () => _runBusy(
                                () => editDocumentPage(
                                  context,
                                  ref.read(documentRepositoryProvider),
                                  page,
                                ),
                              ),
                    ),
                    _ViewerActionButton(
                      icon: LucideIcons.trash2,
                      label: l10n.commonDelete,
                      color: c.statusDanger,
                      onPressed: _busy
                          ? null
                          : () => _runBusy(() async {
                                final deleted = await confirmAndDeletePages(
                                  context,
                                  ref.read(documentRepositoryProvider),
                                  [page],
                                  singlePageNumber: pageNumber,
                                );
                                if (!deleted || !context.mounted) return;
                                if (doc.pages.length <= 1) {
                                  if (context.canPop()) {
                                    context.pop();
                                  } else {
                                    context.go('/doc/${doc.id}');
                                  }
                                } else {
                                  final nextIdx = safeIndex > 0
                                      ? safeIndex - 1
                                      : 1;
                                  setState(
                                    () => _currentPageId = doc.pages[nextIdx].id,
                                  );
                                }
                              }),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ViewerActionButton extends StatelessWidget {
  const _ViewerActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.sw;
    final fg = color ?? c.contentPrimary;
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(SwRadius.md),
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 68, minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: SwSpace.s12,
              vertical: SwSpace.s4,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 20, color: fg),
                const SizedBox(height: SwSpace.s4),
                Text(
                  label,
                  style: Theme.of(context)
                      .textTheme
                      .labelSmall
                      ?.copyWith(color: fg),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
