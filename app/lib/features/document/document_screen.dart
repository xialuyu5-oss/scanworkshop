import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/formatters.dart';
import '../../app/scan_actions.dart';
import '../../data/document_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/tokens.dart';
import '../export/export_entry.dart';
import '../ocr/ocr_entry.dart';
import 'document_actions.dart';

/// Document workspace screen:
/// - Below 1024 px: reorderable page grid with multi-select delete and add pages.
/// - From 1024 px: three panes (200 px page rail, zoomable page, 280 px inspector).
class DocumentScreen extends ConsumerStatefulWidget {
  const DocumentScreen({super.key, required this.documentId});

  final int documentId;

  @override
  ConsumerState<DocumentScreen> createState() => _DocumentScreenState();
}

class _DocumentScreenState extends ConsumerState<DocumentScreen> {
  int? _activePageId;
  final Set<int> _selectedPageIds = {};
  bool _busy = false;

  bool get _isSelecting => _selectedPageIds.isNotEmpty;

  DocPage? _resolveActivePage(List<DocPage> pages) {
    if (pages.isEmpty) return null;
    if (_activePageId != null) {
      for (final page in pages) {
        if (page.id == _activePageId) return page;
      }
    }
    return pages.first;
  }

  void _togglePageSelection(int pageId) {
    setState(() {
      if (!_selectedPageIds.add(pageId)) {
        _selectedPageIds.remove(pageId);
      }
    });
  }

  Future<void> _renameDocument(DocumentDetail doc) async {
    final l10n = AppLocalizations.of(context);
    final updated = await showTextInputDialog(
      context: context,
      title: l10n.libraryRenameDocTitle,
      hintText: l10n.libraryDocTitleHint,
      initialValue: doc.title,
      confirmLabel: l10n.commonSave,
    );
    if (updated == null || updated.trim().isEmpty) return;
    await ref
        .read(documentRepositoryProvider)
        .renameDocument(doc.id, updated.trim());
  }

  Future<void> _deleteDocument(DocumentDetail doc) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.commonDelete),
        content: Text(l10n.libraryDeleteDocConfirm(doc.title)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: dialogContext.sw.statusDanger,
              foregroundColor: dialogContext.sw.contentOnAccent,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.commonDelete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(documentRepositoryProvider).deleteDocuments([doc.id]);
    if (mounted) {
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/');
      }
    }
  }

  Future<void> _reorderPages(
    DocumentDetail doc,
    int oldIndex,
    int newIndex,
  ) async {
    if (oldIndex == newIndex) return;
    final ordered = [...doc.pages];
    final moved = ordered.removeAt(oldIndex);
    final targetIndex = newIndex > ordered.length ? ordered.length : newIndex;
    ordered.insert(targetIndex, moved);
    try {
      await ref
          .read(documentRepositoryProvider)
          .reorderPages(doc.id, ordered.map((p) => p.id).toList());
    } on StateError {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context).commonErrorGeneric)),
        );
      }
    }
  }

  Future<void> _runPageMutation(Future<void> Function() action) async {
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
    final width = MediaQuery.sizeOf(context).width;
    final isExpanded = width >= SwBreakpoints.expanded;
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
        if (doc == null) {
          return Scaffold(
            appBar: AppBar(
              leading: IconButton(
                tooltip: l10n.commonBack,
                constraints:
                    const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: const Icon(LucideIcons.arrowLeft),
                onPressed: () =>
                    context.canPop() ? context.pop() : context.go('/'),
              ),
            ),
            body: Center(child: Text(l10n.documentNotFound)),
          );
        }

        final activePage = _resolveActivePage(doc.pages);

        return Scaffold(
          appBar: _isSelecting && !isExpanded
              ? AppBar(
                  leading: IconButton(
                    tooltip: l10n.commonClose,
                    constraints:
                        const BoxConstraints(minWidth: 44, minHeight: 44),
                    icon: const Icon(LucideIcons.x),
                    onPressed: () => setState(() => _selectedPageIds.clear()),
                  ),
                  title: Text(l10n.librarySelectedCount(_selectedPageIds.length)),
                  actions: [
                    IconButton(
                      tooltip: l10n.commonDelete,
                      constraints:
                          const BoxConstraints(minWidth: 44, minHeight: 44),
                      icon: Icon(LucideIcons.trash2, color: c.statusDanger),
                      onPressed: () async {
                        final targets = doc.pages
                            .where((p) => _selectedPageIds.contains(p.id))
                            .toList();
                        final deleted = await confirmAndDeletePages(
                          context,
                          ref.read(documentRepositoryProvider),
                          targets,
                        );
                        if (deleted && mounted) {
                          setState(() => _selectedPageIds.clear());
                        }
                      },
                    ),
                  ],
                )
              : AppBar(
                  leading: IconButton(
                    tooltip: l10n.commonBack,
                    constraints:
                        const BoxConstraints(minWidth: 44, minHeight: 44),
                    icon: const Icon(LucideIcons.arrowLeft),
                    onPressed: () =>
                        context.canPop() ? context.pop() : context.go('/'),
                  ),
                  title: Tooltip(
                    message: l10n.documentEditTitleTooltip,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(SwRadius.sm),
                      onTap: () => _renameDocument(doc),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: SwSpace.s8,
                          vertical: SwSpace.s4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                doc.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: SwSpace.s8),
                            Icon(
                              LucideIcons.pencil,
                              size: 14,
                              color: c.contentTertiary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  actions: [
                    IconButton(
                      tooltip: l10n.documentText,
                      constraints:
                          const BoxConstraints(minWidth: 44, minHeight: 44),
                      icon: const Icon(LucideIcons.fileText),
                      onPressed: () => openOcrText(
                        context,
                        documentId: doc.id,
                        pageId: activePage?.id,
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.documentExport,
                      constraints:
                          const BoxConstraints(minWidth: 44, minHeight: 44),
                      icon: const Icon(LucideIcons.share),
                      onPressed: _busy
                          ? null
                          : () => showExportSheet(context, documentId: doc.id),
                    ),
                    PopupMenuButton<String>(
                      tooltip: l10n.commonMore,
                      icon: const Icon(LucideIcons.ellipsisVertical),
                      onSelected: (value) {
                        switch (value) {
                          case 'add':
                            showScanMenu(
                              context,
                              ref,
                              appendToDocumentId: doc.id,
                            );
                          case 'rename':
                            _renameDocument(doc);
                          case 'select':
                            if (doc.pages.isNotEmpty) {
                              _togglePageSelection(doc.pages.first.id);
                            }
                          case 'delete':
                            _deleteDocument(doc);
                        }
                      },
                      itemBuilder: (context) => [
                        PopupMenuItem(
                          value: 'add',
                          child: Text(l10n.documentAddPages),
                        ),
                        if (!isExpanded && doc.pages.isNotEmpty)
                          PopupMenuItem(
                            value: 'select',
                            child: Text(l10n.documentSelectPages),
                          ),
                        PopupMenuItem(
                          value: 'rename',
                          child: Text(l10n.commonRename),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text(l10n.commonDelete),
                        ),
                      ],
                    ),
                  ],
                ),
          body: doc.pages.isEmpty
              ? _EmptyDocumentPages(
                  onAddPages: () => showScanMenu(
                    context,
                    ref,
                    appendToDocumentId: doc.id,
                  ),
                )
              : isExpanded
                  ? _ThreePaneWorkspace(
                      doc: doc,
                      activePage: activePage!,
                      busy: _busy,
                      onSelectPage: (page) =>
                          setState(() => _activePageId = page.id),
                      onReorder: (oldIndex, newIndex) =>
                          _reorderPages(doc, oldIndex, newIndex),
                      onAddPages: () => showScanMenu(
                        context,
                        ref,
                        appendToDocumentId: doc.id,
                      ),
                      onRotate: (page) => _runPageMutation(
                        () => rotatePageClockwise(
                          context,
                          ref.read(documentRepositoryProvider),
                          page,
                        ),
                      ),
                      onEdit: (page) => _runPageMutation(
                        () => editDocumentPage(
                          context,
                          ref.read(documentRepositoryProvider),
                          page,
                        ),
                      ),
                      onDelete: (page, pageNumber) => _runPageMutation(() async {
                        await confirmAndDeletePages(
                          context,
                          ref.read(documentRepositoryProvider),
                          [page],
                          singlePageNumber: pageNumber,
                        );
                      }),
                      onRecognize: (page) => openOcrText(
                        context,
                        documentId: doc.id,
                        pageId: page.id,
                      ),
                      onExport: () =>
                          showExportSheet(context, documentId: doc.id),
                    )
                  : _CompactPageGrid(
                      doc: doc,
                      selectedIds: _selectedPageIds,
                      selecting: _isSelecting,
                      onTapPage: (page) {
                        if (_isSelecting) {
                          _togglePageSelection(page.id);
                        } else {
                          context.push('/doc/${doc.id}/page/${page.id}');
                        }
                      },
                      onToggleSelect: _togglePageSelection,
                      onReorder: (from, to) => _reorderPages(doc, from, to),
                    ),
          floatingActionButton: !isExpanded && !_isSelecting
              ? FloatingActionButton.extended(
                  onPressed: () => showScanMenu(
                    context,
                    ref,
                    appendToDocumentId: doc.id,
                  ),
                  icon: const Icon(LucideIcons.plus),
                  label: Text(l10n.documentAddPages),
                )
              : null,
        );
      },
    );
  }
}

class _EmptyDocumentPages extends StatelessWidget {
  const _EmptyDocumentPages({required this.onAddPages});

  final VoidCallback onAddPages;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.sw;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(SwSpace.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.filePlus, size: 40, color: c.contentTertiary),
            const SizedBox(height: SwSpace.s12),
            Text(
              l10n.documentNoPages,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: SwSpace.s16),
            FilledButton.icon(
              onPressed: onAddPages,
              icon: const Icon(LucideIcons.plus, size: 18),
              label: Text(l10n.documentAddPages),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactPageGrid extends StatelessWidget {
  const _CompactPageGrid({
    required this.doc,
    required this.selectedIds,
    required this.selecting,
    required this.onTapPage,
    required this.onToggleSelect,
    required this.onReorder,
  });

  final DocumentDetail doc;
  final Set<int> selectedIds;
  final bool selecting;
  final ValueChanged<DocPage> onTapPage;
  final ValueChanged<int> onToggleSelect;
  final void Function(int fromIndex, int toIndex) onReorder;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.sw;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SwSpace.s16,
            SwSpace.s4,
            SwSpace.s16,
            SwSpace.s8,
          ),
          child: Text(
            l10n.documentReorderHint,
            style: textTheme.bodySmall,
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(
              SwSpace.s16,
              SwSpace.s4,
              SwSpace.s16,
              88,
            ),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 200,
              mainAxisSpacing: SwSpace.s12,
              crossAxisSpacing: SwSpace.s12,
              childAspectRatio: 0.72,
            ),
            itemCount: doc.pages.length,
            itemBuilder: (context, index) {
              final page = doc.pages[index];
              final selected = selectedIds.contains(page.id);

              final tile = _PageGridCard(
                page: page,
                pageNumber: index + 1,
                selected: selected,
                selecting: selecting,
                onTap: () => onTapPage(page),
                onToggleSelect: () => onToggleSelect(page.id),
              );

              if (selecting) return tile;

              return DragTarget<int>(
                onWillAcceptWithDetails: (details) => details.data != index,
                onAcceptWithDetails: (details) =>
                    onReorder(details.data, index),
                builder: (context, candidates, _) {
                  final highlighted = candidates.isNotEmpty;
                  return LongPressDraggable<int>(
                    data: index,
                    feedback: Material(
                      elevation: 6,
                      borderRadius: BorderRadius.circular(SwRadius.lg),
                      child: SizedBox(
                        width: 140,
                        height: 190,
                        child: tile,
                      ),
                    ),
                    childWhenDragging: Opacity(opacity: 0.35, child: tile),
                    child: DecoratedBox(
                      decoration: highlighted
                          ? BoxDecoration(
                              borderRadius: BorderRadius.circular(SwRadius.lg),
                              border: Border.all(
                                color: c.accentPrimary,
                                width: 2,
                              ),
                            )
                          : const BoxDecoration(),
                      child: tile,
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _PageGridCard extends StatelessWidget {
  const _PageGridCard({
    required this.page,
    required this.pageNumber,
    required this.selected,
    required this.selecting,
    required this.onTap,
    required this.onToggleSelect,
  });

  final DocPage page;
  final int pageNumber;
  final bool selected;
  final bool selecting;
  final VoidCallback onTap;
  final VoidCallback onToggleSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.sw;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      label: l10n.documentPageNumber(pageNumber),
      child: Card(
        clipBehavior: Clip.antiAlias,
        color: selected ? c.accentContainer : c.bgSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SwRadius.lg),
          side: BorderSide(
            color: selected ? c.accentPrimary : c.borderSubtle,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    PageImageBox(path: page.thumbPath, fit: BoxFit.cover),
                    if (selecting)
                      Positioned(
                        top: SwSpace.s4,
                        left: SwSpace.s4,
                        child: Checkbox(
                          value: selected,
                          onChanged: (_) => onToggleSelect(),
                          semanticLabel: l10n.documentPageNumber(pageNumber),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: SwSpace.s12,
                  vertical: SwSpace.s8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.documentPageNumber(pageNumber),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelMedium,
                      ),
                    ),
                    if (!selecting)
                      Icon(
                        LucideIcons.gripVertical,
                        size: 14,
                        color: c.contentTertiary,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThreePaneWorkspace extends StatelessWidget {
  const _ThreePaneWorkspace({
    required this.doc,
    required this.activePage,
    required this.busy,
    required this.onSelectPage,
    required this.onReorder,
    required this.onAddPages,
    required this.onRotate,
    required this.onEdit,
    required this.onDelete,
    required this.onRecognize,
    required this.onExport,
  });

  final DocumentDetail doc;
  final DocPage activePage;
  final bool busy;
  final ValueChanged<DocPage> onSelectPage;
  final ReorderCallback onReorder;
  final VoidCallback onAddPages;
  final ValueChanged<DocPage> onRotate;
  final ValueChanged<DocPage> onEdit;
  final void Function(DocPage page, int pageNumber) onDelete;
  final ValueChanged<DocPage> onRecognize;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.sw;
    final textTheme = Theme.of(context).textTheme;
    final activeIndex = doc.pages.indexWhere((p) => p.id == activePage.id);
    final activePageNumber = activeIndex >= 0 ? activeIndex + 1 : 1;

    return Row(
      children: [
        // Left pane: 200 px page rail
        Container(
          key: const Key('document_page_rail'),
          width: 200,
          decoration: BoxDecoration(
            color: c.bgSurface,
            border: Border(right: BorderSide(color: c.borderSubtle)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ReorderableListView.builder(
                  padding: const EdgeInsets.all(SwSpace.s12),
                  buildDefaultDragHandles: false,
                  itemCount: doc.pages.length,
                  onReorderItem: onReorder,
                  itemBuilder: (context, index) {
                    final page = doc.pages[index];
                    final selected = page.id == activePage.id;
                    return Padding(
                      key: ValueKey(page.id),
                      padding: const EdgeInsets.only(bottom: SwSpace.s12),
                      child: ReorderableDragStartListener(
                        index: index,
                        child: Semantics(
                          button: true,
                          selected: selected,
                          label: l10n.documentPageNumber(index + 1),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(SwRadius.md),
                            onTap: () => onSelectPage(page),
                            child: Container(
                              padding: const EdgeInsets.all(SwSpace.s8),
                              decoration: BoxDecoration(
                                color: selected
                                    ? c.accentContainer
                                    : c.bgSurfaceAlt,
                                borderRadius:
                                    BorderRadius.circular(SwRadius.md),
                                border: Border.all(
                                  color: selected
                                      ? c.accentPrimary
                                      : c.borderSubtle,
                                  width: selected ? 2 : 1,
                                ),
                              ),
                              child: Column(
                                children: [
                                  AspectRatio(
                                    aspectRatio: 0.75,
                                    child: ClipRRect(
                                      borderRadius:
                                          BorderRadius.circular(SwRadius.sm),
                                      child: PageImageBox(
                                        path: page.thumbPath,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: SwSpace.s8),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        l10n.documentPageNumber(index + 1),
                                        style: textTheme.labelSmall?.copyWith(
                                          color: selected
                                              ? c.accentOnContainer
                                              : c.contentSecondary,
                                        ),
                                      ),
                                      Icon(
                                        LucideIcons.gripVertical,
                                        size: 14,
                                        color: c.contentTertiary,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const Divider(),
              Padding(
                padding: const EdgeInsets.all(SwSpace.s12),
                child: OutlinedButton.icon(
                  onPressed: onAddPages,
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: Text(l10n.documentAddPages),
                ),
              ),
            ],
          ),
        ),

        // Center pane: zoomable page preview
        Expanded(
          child: ColoredBox(
            color: c.bgCanvas,
            child: Stack(
              children: [
                Positioned.fill(
                  child: InteractiveViewer(
                    minScale: 0.5,
                    maxScale: 5.0,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(SwSpace.s24),
                        child: PageImageBox(
                          path: activePage.pagePath,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
                ),
                if (busy)
                  const Positioned(
                    top: SwSpace.s16,
                    right: SwSpace.s16,
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                  ),
              ],
            ),
          ),
        ),

        // Right pane: 280 px inspector
        Container(
          key: const Key('document_inspector'),
          width: 280,
          decoration: BoxDecoration(
            color: c.bgSurface,
            border: Border(left: BorderSide(color: c.borderSubtle)),
          ),
          child: ListView(
            padding: const EdgeInsets.all(SwSpace.s16),
            children: [
              Text(
                l10n.documentPageNumber(activePageNumber),
                style: textTheme.titleSmall,
              ),
              const SizedBox(height: SwSpace.s12),
              _InspectorRow(
                label: l10n.documentInspectorSize,
                value: '${activePage.width} × ${activePage.height} px',
              ),
              const SizedBox(height: SwSpace.s8),
              _InspectorRow(
                label: l10n.documentInspectorFilter,
                value: localizedFilterName(l10n, activePage.draft.filter),
              ),
              const SizedBox(height: SwSpace.s16),
              const Divider(),
              const SizedBox(height: SwSpace.s16),
              Text(
                l10n.documentInspectorActions,
                style: textTheme.labelMedium?.copyWith(
                  color: c.contentSecondary,
                ),
              ),
              const SizedBox(height: SwSpace.s12),
              OutlinedButton.icon(
                onPressed: busy ? null : () => onRotate(activePage),
                icon: const Icon(LucideIcons.rotateCw, size: 16),
                label: Text(l10n.documentRotate),
              ),
              const SizedBox(height: SwSpace.s8),
              OutlinedButton.icon(
                onPressed: busy ? null : () => onEdit(activePage),
                icon: const Icon(LucideIcons.slidersHorizontal, size: 16),
                label: Text(l10n.documentEdit),
              ),
              const SizedBox(height: SwSpace.s8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.statusDanger,
                ),
                onPressed: busy
                    ? null
                    : () => onDelete(activePage, activePageNumber),
                icon: const Icon(LucideIcons.trash2, size: 16),
                label: Text(l10n.documentDeletePage),
              ),
              const SizedBox(height: SwSpace.s20),
              const Divider(),
              const SizedBox(height: SwSpace.s16),
              Text(
                l10n.documentInspectorText,
                style: textTheme.labelMedium?.copyWith(
                  color: c.contentSecondary,
                ),
              ),
              const SizedBox(height: SwSpace.s8),
              Container(
                padding: const EdgeInsets.all(SwSpace.s12),
                decoration: BoxDecoration(
                  color: c.bgSurfaceAlt,
                  borderRadius: BorderRadius.circular(SwRadius.md),
                  border: Border.all(color: c.borderSubtle),
                ),
                child: Text(
                  (activePage.ocrText == null ||
                          activePage.ocrText!.trim().isEmpty)
                      ? l10n.documentInspectorNoText
                      : activePage.ocrText!,
                  maxLines: 8,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: (activePage.ocrText == null ||
                            activePage.ocrText!.trim().isEmpty)
                        ? c.contentTertiary
                        : c.contentPrimary,
                  ),
                ),
              ),
              const SizedBox(height: SwSpace.s16),
              OutlinedButton.icon(
                onPressed: () => onRecognize(activePage),
                icon: const Icon(LucideIcons.scanText, size: 16),
                label: Text(l10n.documentRecognizeText),
              ),
              const SizedBox(height: SwSpace.s8),
              FilledButton.icon(
                onPressed: busy ? null : onExport,
                icon: const Icon(LucideIcons.share, size: 16),
                label: Text(l10n.documentExport),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _InspectorRow extends StatelessWidget {
  const _InspectorRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.sw;
    final textTheme = Theme.of(context).textTheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: textTheme.bodySmall),
        const SizedBox(width: SwSpace.s8),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: textTheme.bodyMedium?.copyWith(color: c.contentPrimary),
          ),
        ),
      ],
    );
  }
}
