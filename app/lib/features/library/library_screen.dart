import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/formatters.dart';
import '../../app/scan_actions.dart';
import '../../data/document_repository.dart';
import '../../data/settings.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/tokens.dart';
import '../capture/scan_flow.dart';
import '../export/export_entry.dart';

/// Query parameters for watching documents in the library.
@immutable
class LibraryQuery {
  const LibraryQuery({
    this.folderId,
    this.query = '',
    this.sort = DocumentSort.updatedDesc,
  });

  final int? folderId;
  final String query;
  final DocumentSort sort;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LibraryQuery &&
          folderId == other.folderId &&
          query == other.query &&
          sort == other.sort;

  @override
  int get hashCode => Object.hash(folderId, query, sort);
}

final _documentsStreamProvider =
    StreamProvider.family<List<DocumentSummary>, LibraryQuery>((ref, params) {
  return ref.watch(documentRepositoryProvider).watchDocuments(
        folderId: params.folderId,
        query: params.query,
        sort: params.sort,
      );
});

/// Main document library screen supporting all documents or a single folder.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key, this.folderId});

  final int? folderId;

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  DocumentSort _sort = DocumentSort.updatedDesc;
  final Set<int> _selectedIds = {};

  bool get _isSelecting => _selectedIds.isNotEmpty;

  @override
  void didUpdateWidget(covariant LibraryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.folderId != widget.folderId && _selectedIds.isNotEmpty) {
      _selectedIds.clear();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _toggleSelection(int id) {
    setState(() {
      if (!_selectedIds.add(id)) {
        _selectedIds.remove(id);
      }
    });
  }

  void _clearSelection() {
    setState(() => _selectedIds.clear());
  }

  void _selectAll(List<DocumentSummary> docs) {
    setState(() {
      _selectedIds
        ..clear()
        ..addAll(docs.map((d) => d.id));
    });
  }

  Future<void> _renameDoc(DocumentSummary doc) async {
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

  Future<void> _moveDocs(List<int> ids) async {
    final l10n = AppLocalizations.of(context);
    final folders = ref.read(foldersProvider).value ?? const <Folder>[];
    final choice = await showModalBottomSheet<_MoveTarget>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SwSpace.s20,
                SwSpace.s4,
                SwSpace.s20,
                SwSpace.s8,
              ),
              child: Text(
                l10n.libraryMoveToFolder,
                style: Theme.of(sheetContext).textTheme.titleSmall,
              ),
            ),
            ListTile(
              minTileHeight: 48,
              leading: const Icon(LucideIcons.files),
              title: Text(l10n.libraryNoFolder),
              onTap: () => Navigator.of(sheetContext)
                  .pop(const _MoveTarget(null)),
            ),
            for (final folder in folders)
              ListTile(
                minTileHeight: 48,
                leading: const Icon(LucideIcons.folder),
                title: Text(folder.name),
                onTap: () => Navigator.of(sheetContext)
                    .pop(_MoveTarget(folder.id)),
              ),
            const SizedBox(height: SwSpace.s8),
          ],
        ),
      ),
    );
    if (choice == null) return;
    await ref
        .read(documentRepositoryProvider)
        .moveToFolder(ids, choice.folderId);
    if (mounted) _clearSelection();
  }

  Future<void> _deleteDocs(List<DocumentSummary> targets) async {
    if (targets.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final message = targets.length == 1
        ? l10n.libraryDeleteDocConfirm(targets.first.title)
        : l10n.libraryDeleteDocsConfirm(targets.length);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.commonDelete),
        content: Text(message),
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
    await ref
        .read(documentRepositoryProvider)
        .deleteDocuments(targets.map((d) => d.id).toList());
    if (mounted) _clearSelection();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.sw;
    final width = MediaQuery.sizeOf(context).width;
    final isNarrow = width < SwBreakpoints.medium;

    final settings = ref.watch(settingsProvider);
    final viewMode = settings.libraryViewMode;
    final folders = ref.watch(foldersProvider).value ?? const <Folder>[];
    final currentFolder = widget.folderId == null
        ? null
        : folders.where((f) => f.id == widget.folderId).firstOrNull;

    final docsAsync = ref.watch(
      _documentsStreamProvider(
        LibraryQuery(
          folderId: widget.folderId,
          query: _searchQuery,
          sort: _sort,
        ),
      ),
    );
    final docs = docsAsync.value ?? const <DocumentSummary>[];

    final pageTitle = currentFolder?.name ?? l10n.libraryTitle;

    return Scaffold(
      appBar: _isSelecting
          ? AppBar(
              leading: IconButton(
                tooltip: l10n.commonClose,
                constraints:
                    const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: const Icon(LucideIcons.x),
                onPressed: _clearSelection,
              ),
              title: Text(l10n.librarySelectedCount(_selectedIds.length)),
              actions: [
                IconButton(
                  tooltip: l10n.librarySelectAll,
                  constraints:
                      const BoxConstraints(minWidth: 44, minHeight: 44),
                  icon: const Icon(LucideIcons.checkCheck),
                  onPressed: () => _selectAll(docs),
                ),
                IconButton(
                  tooltip: l10n.libraryMoveToFolder,
                  constraints:
                      const BoxConstraints(minWidth: 44, minHeight: 44),
                  icon: const Icon(LucideIcons.folderInput),
                  onPressed: () => _moveDocs(_selectedIds.toList()),
                ),
                IconButton(
                  tooltip: l10n.commonDelete,
                  constraints:
                      const BoxConstraints(minWidth: 44, minHeight: 44),
                  icon: Icon(LucideIcons.trash2, color: c.statusDanger),
                  onPressed: () {
                    final selectedDocs = docs
                        .where((d) => _selectedIds.contains(d.id))
                        .toList();
                    _deleteDocs(selectedDocs);
                  },
                ),
              ],
            )
          : AppBar(
              title: Text(pageTitle),
              actions: [
                IconButton(
                  key: const Key('library_view_toggle'),
                  tooltip: viewMode == LibraryViewMode.list
                      ? l10n.libraryViewGrid
                      : l10n.libraryViewList,
                  constraints:
                      const BoxConstraints(minWidth: 44, minHeight: 44),
                  icon: Icon(
                    viewMode == LibraryViewMode.list
                        ? LucideIcons.layoutGrid
                        : LucideIcons.list,
                  ),
                  onPressed: () {
                    final next = viewMode == LibraryViewMode.list
                        ? LibraryViewMode.grid
                        : LibraryViewMode.list;
                    ref.read(settingsProvider.notifier).setLibraryViewMode(next);
                  },
                ),
                PopupMenuButton<DocumentSort>(
                  key: const Key('library_sort_menu'),
                  tooltip: l10n.librarySort,
                  icon: const Icon(LucideIcons.arrowUpDown),
                  initialValue: _sort,
                  onSelected: (sort) => setState(() => _sort = sort),
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: DocumentSort.updatedDesc,
                      child: _SortMenuItem(
                        label: l10n.librarySortUpdated,
                        selected: _sort == DocumentSort.updatedDesc,
                      ),
                    ),
                    PopupMenuItem(
                      value: DocumentSort.createdDesc,
                      child: _SortMenuItem(
                        label: l10n.librarySortCreated,
                        selected: _sort == DocumentSort.createdDesc,
                      ),
                    ),
                    PopupMenuItem(
                      value: DocumentSort.titleAsc,
                      child: _SortMenuItem(
                        label: l10n.librarySortTitle,
                        selected: _sort == DocumentSort.titleAsc,
                      ),
                    ),
                  ],
                ),
                if (isNarrow)
                  IconButton(
                    key: const Key('library_settings_button'),
                    tooltip: l10n.libraryOpenSettings,
                    constraints:
                        const BoxConstraints(minWidth: 44, minHeight: 44),
                    icon: const Icon(LucideIcons.settings),
                    onPressed: () => context.go('/settings'),
                  ),
              ],
            ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              SwSpace.s16,
              SwSpace.s8,
              SwSpace.s16,
              SwSpace.s8,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: const Key('library_search_field'),
                  controller: _searchController,
                  onChanged: (value) => setState(() => _searchQuery = value),
                  decoration: InputDecoration(
                    hintText: l10n.librarySearchHint,
                    prefixIcon: const Icon(LucideIcons.search, size: 18),
                    suffixIcon: _searchQuery.isEmpty
                        ? null
                        : IconButton(
                            tooltip: l10n.libraryClearSearch,
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            icon: const Icon(LucideIcons.x, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          ),
                  ),
                ),
                const SizedBox(height: SwSpace.s8),
                _LocalOnlyPill(label: l10n.commonLocalOnly),
              ],
            ),
          ),
          if (isNarrow)
            _FolderChipRow(
              folders: folders,
              activeFolderId: widget.folderId,
              onSelectFolder: (id) {
                if (id == null) {
                  context.go('/');
                } else {
                  context.go('/folder/$id');
                }
              },
              onNewFolder: () => showCreateFolderDialog(context, ref),
            ),
          Expanded(
            child: docsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => Center(child: Text(l10n.commonErrorGeneric)),
              data: (items) {
                if (items.isEmpty) {
                  return _LibraryEmptyState(
                    hasSearchQuery: _searchQuery.trim().isNotEmpty,
                    isFolder: widget.folderId != null,
                    onClearSearch: () {
                      _searchController.clear();
                      setState(() => _searchQuery = '');
                    },
                    onCamera: cameraCaptureSupported
                        ? () => runCameraScan(
                              context,
                              ref,
                              folderId: widget.folderId,
                            )
                        : null,
                    onImportImages: () => runImportImages(
                      context,
                      ref,
                      folderId: widget.folderId,
                    ),
                    onImportPdf: () => runImportPdf(
                      context,
                      ref,
                      folderId: widget.folderId,
                    ),
                  );
                }

                if (viewMode == LibraryViewMode.grid) {
                  return _DocumentGrid(
                    docs: items,
                    selectedIds: _selectedIds,
                    selecting: _isSelecting,
                    onTap: (doc) => _isSelecting
                        ? _toggleSelection(doc.id)
                        : context.push('/doc/${doc.id}'),
                    onLongPress: (doc) => _toggleSelection(doc.id),
                    onRename: _renameDoc,
                    onMove: (doc) => _moveDocs([doc.id]),
                    onExport: (doc) =>
                        showExportSheet(context, documentId: doc.id),
                    onDelete: (doc) => _deleteDocs([doc]),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    SwSpace.s16,
                    SwSpace.s8,
                    SwSpace.s16,
                    SwSpace.s32,
                  ),
                  itemCount: items.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: SwSpace.s12),
                  itemBuilder: (context, index) {
                    final doc = items[index];
                    return _DocumentListTile(
                      doc: doc,
                      selected: _selectedIds.contains(doc.id),
                      selecting: _isSelecting,
                      onTap: () => _isSelecting
                          ? _toggleSelection(doc.id)
                          : context.push('/doc/${doc.id}'),
                      onLongPress: () => _toggleSelection(doc.id),
                      onToggleSelect: () => _toggleSelection(doc.id),
                      onRename: () => _renameDoc(doc),
                      onMove: () => _moveDocs([doc.id]),
                      onExport: () =>
                          showExportSheet(context, documentId: doc.id),
                      onDelete: () => _deleteDocs([doc]),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _MoveTarget {
  const _MoveTarget(this.folderId);
  final int? folderId;
}

class _SortMenuItem extends StatelessWidget {
  const _SortMenuItem({required this.label, required this.selected});

  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 20,
          child: selected
              ? Icon(
                  LucideIcons.check,
                  size: 16,
                  color: context.sw.accentPrimary,
                )
              : null,
        ),
        const SizedBox(width: SwSpace.s8),
        Text(label),
      ],
    );
  }
}

class _LocalOnlyPill extends StatelessWidget {
  const _LocalOnlyPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.sw;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: const Key('library_local_only_pill'),
      padding: const EdgeInsets.symmetric(
        horizontal: SwSpace.s12,
        vertical: SwSpace.s4,
      ),
      decoration: BoxDecoration(
        color: c.bgSurfaceAlt,
        borderRadius: BorderRadius.circular(SwRadius.full),
        border: Border.all(color: c.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.shieldCheck, size: 14, color: c.statusSuccess),
          const SizedBox(width: SwSpace.s8),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelSmall?.copyWith(color: c.contentSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _FolderChipRow extends StatelessWidget {
  const _FolderChipRow({
    required this.folders,
    required this.activeFolderId,
    required this.onSelectFolder,
    required this.onNewFolder,
  });

  final List<Folder> folders;
  final int? activeFolderId;
  final ValueChanged<int?> onSelectFolder;
  final VoidCallback onNewFolder;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: SwSpace.s16),
        children: [
          Padding(
            padding: const EdgeInsets.only(right: SwSpace.s8),
            child: ChoiceChip(
              label: Text(l10n.shellAllDocuments),
              selected: activeFolderId == null,
              onSelected: (_) => onSelectFolder(null),
            ),
          ),
          for (final folder in folders)
            Padding(
              padding: const EdgeInsets.only(right: SwSpace.s8),
              child: ChoiceChip(
                label: Text(folder.name),
                selected: activeFolderId == folder.id,
                onSelected: (_) => onSelectFolder(folder.id),
              ),
            ),
          ActionChip(
            avatar: const Icon(LucideIcons.folderPlus, size: 16),
            label: Text(l10n.shellNewFolder),
            onPressed: onNewFolder,
          ),
        ],
      ),
    );
  }
}

class _LibraryEmptyState extends StatelessWidget {
  const _LibraryEmptyState({
    required this.hasSearchQuery,
    required this.isFolder,
    required this.onClearSearch,
    required this.onCamera,
    required this.onImportImages,
    required this.onImportPdf,
  });

  final bool hasSearchQuery;
  final bool isFolder;
  final VoidCallback onClearSearch;
  final VoidCallback? onCamera;
  final VoidCallback onImportImages;
  final VoidCallback onImportPdf;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.sw;
    final textTheme = Theme.of(context).textTheme;

    final String title;
    final String body;
    final IconData icon;

    if (hasSearchQuery) {
      title = l10n.librarySearchEmptyTitle;
      body = l10n.librarySearchEmptyBody;
      icon = LucideIcons.search;
    } else if (isFolder) {
      title = l10n.libraryEmptyFolderTitle;
      body = l10n.libraryEmptyFolderBody;
      icon = LucideIcons.folderOpen;
    } else {
      title = l10n.libraryEmptyTitle;
      body = l10n.libraryEmptyBody;
      icon = LucideIcons.scanLine;
    }

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(SwSpace.s24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: c.accentContainer,
                  borderRadius: BorderRadius.circular(SwRadius.lg),
                ),
                child: Icon(icon, size: 30, color: c.accentPrimary),
              ),
              const SizedBox(height: SwSpace.s16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: textTheme.titleMedium,
              ),
              const SizedBox(height: SwSpace.s8),
              Text(
                body,
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(color: c.contentSecondary),
              ),
              const SizedBox(height: SwSpace.s24),
              if (hasSearchQuery)
                OutlinedButton(
                  onPressed: onClearSearch,
                  child: Text(l10n.libraryClearSearch),
                )
              else
                Wrap(
                  spacing: SwSpace.s12,
                  runSpacing: SwSpace.s12,
                  alignment: WrapAlignment.center,
                  children: [
                    if (onCamera != null)
                      FilledButton.icon(
                        onPressed: onCamera,
                        icon: const Icon(LucideIcons.camera, size: 18),
                        label: Text(l10n.shellScanCamera),
                      ),
                    OutlinedButton.icon(
                      onPressed: onImportImages,
                      icon: const Icon(LucideIcons.imagePlus, size: 18),
                      label: Text(l10n.shellImportImages),
                    ),
                    OutlinedButton.icon(
                      onPressed: onImportPdf,
                      icon: const Icon(LucideIcons.fileUp, size: 18),
                      label: Text(l10n.shellImportPdf),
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

class _DocumentListTile extends StatelessWidget {
  const _DocumentListTile({
    required this.doc,
    required this.selected,
    required this.selecting,
    required this.onTap,
    required this.onLongPress,
    required this.onToggleSelect,
    required this.onRename,
    required this.onMove,
    required this.onExport,
    required this.onDelete,
  });

  final DocumentSummary doc;
  final bool selected;
  final bool selecting;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onToggleSelect;
  final VoidCallback onRename;
  final VoidCallback onMove;
  final VoidCallback onExport;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.sw;
    final textTheme = Theme.of(context).textTheme;
    final meta =
        '${l10n.commonPageCount(doc.pageCount)} · ${formatDocumentTimestamp(context, doc.updatedAt)} · ${formatBytes(doc.sizeBytes)}';

    return Card(
      color: selected ? c.accentContainer : c.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SwRadius.lg),
        side: BorderSide(
          color: selected ? c.accentPrimary : c.borderSubtle,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(SwRadius.lg),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(SwSpace.s12),
          child: Row(
            children: [
              if (selecting)
                Padding(
                  padding: const EdgeInsets.only(right: SwSpace.s8),
                  child: Checkbox(
                    value: selected,
                    onChanged: (_) => onToggleSelect(),
                    semanticLabel: doc.title,
                  ),
                ),
              _CoverThumbnail(path: doc.coverThumbPath, width: 52, height: 68),
              const SizedBox(width: SwSpace.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      doc.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall,
                    ),
                    const SizedBox(height: SwSpace.s4),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (!selecting)
                _DocOverflowMenu(
                  onRename: onRename,
                  onMove: onMove,
                  onExport: onExport,
                  onDelete: onDelete,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DocumentGrid extends StatelessWidget {
  const _DocumentGrid({
    required this.docs,
    required this.selectedIds,
    required this.selecting,
    required this.onTap,
    required this.onLongPress,
    required this.onRename,
    required this.onMove,
    required this.onExport,
    required this.onDelete,
  });

  final List<DocumentSummary> docs;
  final Set<int> selectedIds;
  final bool selecting;
  final ValueChanged<DocumentSummary> onTap;
  final ValueChanged<DocumentSummary> onLongPress;
  final ValueChanged<DocumentSummary> onRename;
  final ValueChanged<DocumentSummary> onMove;
  final ValueChanged<DocumentSummary> onExport;
  final ValueChanged<DocumentSummary> onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.sw;
    final textTheme = Theme.of(context).textTheme;

    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(
        SwSpace.s16,
        SwSpace.s8,
        SwSpace.s16,
        SwSpace.s32,
      ),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 220,
        mainAxisSpacing: SwSpace.s12,
        crossAxisSpacing: SwSpace.s12,
        childAspectRatio: 0.72,
      ),
      itemCount: docs.length,
      itemBuilder: (context, index) {
        final doc = docs[index];
        final selected = selectedIds.contains(doc.id);
        final meta =
            '${l10n.commonPageCount(doc.pageCount)} · ${formatBytes(doc.sizeBytes)}';

        return Card(
          clipBehavior: Clip.antiAlias,
          color: selected ? c.accentContainer : c.bgSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SwRadius.lg),
            side: BorderSide(
              color: selected ? c.accentPrimary : c.borderSubtle,
            ),
          ),
          child: InkWell(
            onTap: () => onTap(doc),
            onLongPress: () => onLongPress(doc),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _CoverThumbnail(
                        path: doc.coverThumbPath,
                        borderRadius: 0,
                      ),
                      if (selecting)
                        Positioned(
                          top: SwSpace.s4,
                          left: SwSpace.s4,
                          child: Checkbox(
                            value: selected,
                            onChanged: (_) => onLongPress(doc),
                            semanticLabel: doc.title,
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    SwSpace.s12,
                    SwSpace.s8,
                    SwSpace.s4,
                    SwSpace.s8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              doc.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.labelMedium,
                            ),
                            const SizedBox(height: SwSpace.s2),
                            Text(
                              meta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      if (!selecting)
                        _DocOverflowMenu(
                          onRename: () => onRename(doc),
                          onMove: () => onMove(doc),
                          onExport: () => onExport(doc),
                          onDelete: () => onDelete(doc),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DocOverflowMenu extends StatelessWidget {
  const _DocOverflowMenu({
    required this.onRename,
    required this.onMove,
    required this.onExport,
    required this.onDelete,
  });

  final VoidCallback onRename;
  final VoidCallback onMove;
  final VoidCallback onExport;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PopupMenuButton<String>(
      tooltip: l10n.commonMore,
      icon: const Icon(LucideIcons.ellipsisVertical, size: 18),
      onSelected: (value) {
        switch (value) {
          case 'rename':
            onRename();
          case 'move':
            onMove();
          case 'export':
            onExport();
          case 'delete':
            onDelete();
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(value: 'rename', child: Text(l10n.commonRename)),
        PopupMenuItem(value: 'move', child: Text(l10n.libraryMoveToFolder)),
        PopupMenuItem(value: 'export', child: Text(l10n.libraryExport)),
        PopupMenuItem(value: 'delete', child: Text(l10n.commonDelete)),
      ],
    );
  }
}

class _CoverThumbnail extends StatelessWidget {
  const _CoverThumbnail({
    required this.path,
    this.width,
    this.height,
    this.borderRadius = SwRadius.sm,
  });

  final String? path;
  final double? width;
  final double? height;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final c = context.sw;
    final hasFile = path != null && path!.isNotEmpty && File(path!).existsSync();

    final Widget content = hasFile
        ? Image.file(
            File(path!),
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => _placeholder(c),
          )
        : _placeholder(c);

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(
        width: width,
        height: height,
        child: content,
      ),
    );
  }

  Widget _placeholder(SwColors c) => ColoredBox(
        color: c.bgSunken,
        child: Center(
          child: Icon(
            LucideIcons.fileText,
            size: 24,
            color: c.contentTertiary,
          ),
        ),
      );
}
