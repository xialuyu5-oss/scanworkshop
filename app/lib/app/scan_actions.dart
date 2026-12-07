import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path/path.dart' as p;

import '../data/document_repository.dart';
import '../data/import_service.dart';
import '../data/settings.dart';
import '../engine/engine_provider.dart';
import '../engine/page_draft.dart';
import '../features/capture/scan_flow.dart';
import '../features/ocr/ocr_service.dart';
import '../l10n/app_localizations.dart';
import '../ui/tokens.dart';
import 'file_type_groups.dart';
import 'formatters.dart';

/// Shared folders stream used by both the sidebar and library chips.
final foldersProvider = StreamProvider<List<Folder>>((ref) {
  return ref.watch(documentRepositoryProvider).watchFolders();
});

/// Opens the scan / import action sheet.
Future<void> showScanMenu(
  BuildContext context,
  WidgetRef ref, {
  int? folderId,
  int? appendToDocumentId,
}) async {
  final l10n = AppLocalizations.of(context);
  final action = await showModalBottomSheet<_ScanMenuAction>(
    context: context,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(bottom: SwSpace.s12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (cameraCaptureSupported)
              ListTile(
                minTileHeight: 52,
                leading: const Icon(LucideIcons.camera),
                title: Text(l10n.shellScanCamera),
                onTap: () =>
                    Navigator.of(sheetContext).pop(_ScanMenuAction.camera),
              ),
            ListTile(
              minTileHeight: 52,
              leading: const Icon(LucideIcons.imagePlus),
              title: Text(l10n.shellImportImages),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_ScanMenuAction.importImages),
            ),
            ListTile(
              minTileHeight: 52,
              leading: const Icon(LucideIcons.fileUp),
              title: Text(l10n.shellImportPdf),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_ScanMenuAction.importPdf),
            ),
          ],
        ),
      ),
    ),
  );

  if (!context.mounted || action == null) return;

  switch (action) {
    case _ScanMenuAction.camera:
      await runCameraScan(
        context,
        ref,
        folderId: folderId,
        appendToDocumentId: appendToDocumentId,
      );
    case _ScanMenuAction.importImages:
      await runImportImages(
        context,
        ref,
        folderId: folderId,
        appendToDocumentId: appendToDocumentId,
      );
    case _ScanMenuAction.importPdf:
      await runImportPdf(
        context,
        ref,
        folderId: folderId,
        appendToDocumentId: appendToDocumentId,
      );
  }
}

enum _ScanMenuAction { camera, importImages, importPdf }

/// Runs camera capture and stores the returned drafts.
Future<void> runCameraScan(
  BuildContext context,
  WidgetRef ref, {
  int? folderId,
  int? appendToDocumentId,
}) async {
  final drafts = await startCameraFlow(context);
  if (!context.mounted || drafts == null || drafts.isEmpty) return;
  await _storeDrafts(
    context,
    ref,
    drafts: drafts,
    folderId: folderId,
    appendToDocumentId: appendToDocumentId,
  );
}

/// Picks images, imports them into temp storage, opens [startImportFlow],
/// and stores the resulting document/pages.
Future<void> runImportImages(
  BuildContext context,
  WidgetRef ref, {
  int? folderId,
  int? appendToDocumentId,
}) async {
  final l10n = AppLocalizations.of(context);
  final paths = await _pickImagePaths(l10n.shellImportImages);
  if (!context.mounted || paths.isEmpty) return;

  final engine = ref.read(scanEngineProvider);
  final result = await _runWithProgressDialog<ImportBatchResult<String>>(
    context: context,
    initialTotal: paths.length,
    work: (cancelToken, updateProgress) => importImageFiles(
      engine: engine,
      inputPaths: paths,
      cancelToken: cancelToken,
      onProgress: updateProgress,
    ),
  );

  if (!context.mounted || result == null) return;

  if (result.failedFiles.isNotEmpty) {
    final files = result.failedFiles.join(', ');
    final formats = supportedImageFormatsLabel();
    _showSnackBar(
      context,
      result.unsupportedHeicFiles.isNotEmpty
          ? l10n.shellImportFailedHeic(files, formats)
          : l10n.shellImportFailedImages(files, formats),
    );
  }

  if (result.cancelled || result.items.isEmpty) return;

  final drafts = await startImportFlow(context, result.items);
  if (!context.mounted || drafts == null || drafts.isEmpty) return;

  await _storeDrafts(
    context,
    ref,
    drafts: drafts,
    folderId: folderId,
    appendToDocumentId: appendToDocumentId,
  );
}

/// Picks one or more PDF files, renders each page via `pdfrx`, and stores
/// them as a document or appends them.
Future<void> runImportPdf(
  BuildContext context,
  WidgetRef ref, {
  int? folderId,
  int? appendToDocumentId,
}) async {
  final l10n = AppLocalizations.of(context);
  final paths = await _pickPdfPaths(l10n.shellImportPdf);
  if (!context.mounted || paths.isEmpty) return;

  final engine = ref.read(scanEngineProvider);
  final result = await _runWithProgressDialog<ImportBatchResult<PageDraft>>(
    context: context,
    initialTotal: paths.length,
    work: (cancelToken, updateProgress) => importPdfFiles(
      engine: engine,
      pdfPaths: paths,
      cancelToken: cancelToken,
      onProgress: updateProgress,
    ),
  );

  if (!context.mounted || result == null) return;

  if (result.failedFiles.isNotEmpty) {
    _showSnackBar(
      context,
      l10n.shellImportFailedFiles(result.failedFiles.join(', ')),
    );
  }

  if (result.cancelled || result.items.isEmpty) return;

  final title = paths.length == 1
      ? p.basenameWithoutExtension(paths.first)
      : null;

  await _storeDrafts(
    context,
    ref,
    drafts: result.items,
    title: title,
    folderId: folderId,
    appendToDocumentId: appendToDocumentId,
  );
}

Future<void> _storeDrafts(
  BuildContext context,
  WidgetRef ref, {
  required List<PageDraft> drafts,
  String? title,
  int? folderId,
  int? appendToDocumentId,
}) async {
  final l10n = AppLocalizations.of(context);
  final repo = ref.read(documentRepositoryProvider);
  final settings = ref.read(settingsProvider);

  try {
    if (appendToDocumentId != null) {
      await repo.addPages(appendToDocumentId, drafts);
      if (settings.autoRecognizeText) {
        unawaited(
          ref
              .read(ocrServiceProvider)
              .recognizeDocumentInBackground(appendToDocumentId),
        );
      }
      return;
    }

    final docId = await repo.createDocument(
      title: title ?? defaultDocumentTitle(l10n),
      drafts: drafts,
      folderId: folderId,
    );
    if (settings.autoRecognizeText) {
      unawaited(
        ref.read(ocrServiceProvider).recognizeDocumentInBackground(docId),
      );
    }
    if (context.mounted) {
      unawaited(context.push('/doc/$docId'));
    }
  } catch (_) {
    if (context.mounted) {
      _showSnackBar(context, l10n.commonErrorGeneric);
    }
  }
}

Future<List<String>> _pickImagePaths(String confirmLabel) async {
  final picked = await openFiles(
    acceptedTypeGroups: [scanImageTypeGroup(confirmLabel)],
    confirmButtonText: confirmLabel,
  );
  return picked
      .map((file) => file.path)
      .where((path) => path.isNotEmpty)
      .toList();
}

Future<List<String>> _pickPdfPaths(String confirmLabel) async {
  final picked = await openFiles(
    acceptedTypeGroups: [pdfTypeGroup(confirmLabel)],
    confirmButtonText: confirmLabel,
  );
  return picked
      .map((file) => file.path)
      .where((path) => path.isNotEmpty)
      .toList();
}

Future<T?> _runWithProgressDialog<T>({
  required BuildContext context,
  required int initialTotal,
  required Future<T> Function(
    ImportCancelToken cancelToken,
    void Function(ImportProgress progress) updateProgress,
  )
  work,
}) async {
  final l10n = AppLocalizations.of(context);
  final cancelToken = ImportCancelToken();
  final progressNotifier = ValueNotifier<ImportProgress>(
    ImportProgress(completed: 0, total: initialTotal, currentName: ''),
  );

  var dialogOpen = true;
  final navigator = Navigator.of(context, rootNavigator: true);

  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text(l10n.shellImportingTitle),
          content: ValueListenableBuilder<ImportProgress>(
            valueListenable: progressNotifier,
            builder: (context, progress, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(value: progress.fraction),
                const SizedBox(height: SwSpace.s12),
                if (progress.currentName.isNotEmpty)
                  Text(
                    l10n.shellImportingProgress(
                      progress.completed + 1 > progress.total
                          ? progress.total
                          : progress.completed + 1,
                      progress.total,
                      progress.currentName,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: cancelToken.cancel,
              child: Text(l10n.commonCancel),
            ),
          ],
        ),
      ),
    ).whenComplete(() {
      dialogOpen = false;
    }),
  );

  try {
    return await work(cancelToken, (progress) {
      progressNotifier.value = progress;
    });
  } finally {
    if (dialogOpen && navigator.canPop()) {
      navigator.pop();
    }
    progressNotifier.dispose();
  }
}

void _showSnackBar(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// Shows a dialog to create a new folder.
Future<void> showCreateFolderDialog(BuildContext context, WidgetRef ref) async {
  final l10n = AppLocalizations.of(context);
  final name = await showTextInputDialog(
    context: context,
    title: l10n.shellNewFolder,
    hintText: l10n.shellFolderNameHint,
    confirmLabel: l10n.commonSave,
  );
  if (name == null || name.trim().isEmpty) return;
  await ref.read(documentRepositoryProvider).createFolder(name.trim());
}

/// Shows a dialog to rename an existing folder.
Future<void> showRenameFolderDialog(
  BuildContext context,
  WidgetRef ref,
  Folder folder,
) async {
  final l10n = AppLocalizations.of(context);
  final name = await showTextInputDialog(
    context: context,
    title: l10n.shellRenameFolder,
    hintText: l10n.shellFolderNameHint,
    initialValue: folder.name,
    confirmLabel: l10n.commonSave,
  );
  if (name == null || name.trim().isEmpty) return;
  await ref
      .read(documentRepositoryProvider)
      .renameFolder(folder.id, name.trim());
}

/// Shows a confirmation dialog and deletes [folder] if confirmed.
Future<bool> showDeleteFolderDialog(
  BuildContext context,
  WidgetRef ref,
  Folder folder,
) async {
  final l10n = AppLocalizations.of(context);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l10n.shellDeleteFolder),
      content: Text(l10n.shellDeleteFolderConfirm(folder.name)),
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
  if (confirmed != true) return false;
  await ref.read(documentRepositoryProvider).deleteFolder(folder.id);
  return true;
}

/// Reusable single-line text input dialog.
Future<String?> showTextInputDialog({
  required BuildContext context,
  required String title,
  required String hintText,
  required String confirmLabel,
  String initialValue = '',
}) async {
  final l10n = AppLocalizations.of(context);
  final controller = TextEditingController(text: initialValue);
  try {
    return await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(hintText: hintText),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  } finally {
    controller.dispose();
  }
}
