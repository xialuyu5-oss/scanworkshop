import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/document_repository.dart';
import '../../engine/scan_engine.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/tokens.dart';
import '../capture/capture_temp_dir.dart';
import '../capture/scan_flow.dart';

/// Watches one document and its ordered pages.
final documentDetailProvider =
    StreamProvider.family<DocumentDetail?, int>((ref, documentId) {
  return ref.watch(documentRepositoryProvider).watchDocument(documentId);
});

/// Returns the next clockwise 90-degree rotation.
ScanRotation nextClockwiseRotation(ScanRotation current) => switch (current) {
      ScanRotation.deg0 => ScanRotation.deg90,
      ScanRotation.deg90 => ScanRotation.deg180,
      ScanRotation.deg180 => ScanRotation.deg270,
      ScanRotation.deg270 => ScanRotation.deg0,
    };

/// Rotates [page] 90 degrees clockwise and re-renders it through the repository.
Future<void> rotatePageClockwise(
  BuildContext context,
  DocumentRepository repo,
  DocPage page,
) async {
  try {
    final updated = page.draft.copyWith(
      rotation: nextClockwiseRotation(page.draft.rotation),
    );
    await repo.updatePageForVersion(page.id, page.imageVersion, updated);
  } on PageVersionConflict {
    if (context.mounted) {
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.documentEditConflict)));
    }
  } catch (_) {
    if (context.mounted) {
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.commonErrorGeneric)));
    }
  }
}

/// Edits the opened page version and keeps the local draft on a save conflict.
Future<void> editDocumentPage(
  BuildContext context,
  DocumentRepository repo,
  DocPage page,
) async {
  final openedVersion = page.imageVersion;
  final tempDirectory = ProviderScope.containerOf(context, listen: false)
      .read(captureTempDirProvider);
  File? sourceCopy;
  try {
    // A replacement deletes the old source. Keep it available to this editor
    // (including crop and preview) until the user saves or discards the draft.
    sourceCopy = File(await createCaptureTempFilePath(
      await tempDirectory(),
      prefix: 'document_edit',
    ));
    await File(page.sourcePath).copy(sourceCopy.path);
    if (!context.mounted) return;
    final edited = await editPageFlow(
      context,
      page.draft.copyWith(sourcePath: sourceCopy.path),
    );
    if (edited == null || !context.mounted) return;
    try {
      // Apply the edits to the stored source, preserving its sheet metadata.
      await repo.updatePageForVersion(
        page.id,
        openedVersion,
        page.draft.copyWith(
          quad: edited.quad,
          paper: edited.paper,
          rotation: edited.rotation,
          filter: edited.filter,
          brightness: edited.brightness,
          contrast: edited.contrast,
        ),
      );
    } on PageVersionConflict {
      var draft = edited;
      while (true) {
        if (!context.mounted) return;
        final l10n = AppLocalizations.of(context);
        final discard = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            content: Text(l10n.documentEditConflict),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(l10n.captureDiscardConfirm),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(l10n.captureKeepEditing),
              ),
            ],
          ),
        );
        if (discard == true || !context.mounted) return;
        // Closing the review cancels that review's changes. The earlier
        // unsaved draft still belongs to the user until they select Discard.
        draft = await editPageFlow(context, draft) ?? draft;
      }
    }
  } catch (_) {
    if (context.mounted) {
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.commonErrorGeneric)));
    }
  } finally {
    if (sourceCopy != null) {
      try {
        await sourceCopy.delete();
      } on FileSystemException {
        // The temporary directory may already have been cleaned.
      }
    }
  }
}

/// Prompts for confirmation and deletes the given [pages]. Returns true if deleted.
Future<bool> confirmAndDeletePages(
  BuildContext context,
  DocumentRepository repo,
  List<DocPage> pages, {
  int? singlePageNumber,
}) async {
  if (pages.isEmpty) return false;
  final l10n = AppLocalizations.of(context);
  final message = pages.length == 1 && singlePageNumber != null
      ? l10n.documentDeletePageConfirm(singlePageNumber)
      : l10n.documentDeletePagesConfirm(pages.length);

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l10n.documentDeletePage),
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
  if (confirmed != true) return false;
  await repo.deletePages(pages.map((p) => p.id).toList());
  return true;
}

/// Displays a stored page image file with a safe placeholder fallback.
class PageImageBox extends StatelessWidget {
  const PageImageBox({
    super.key,
    required this.path,
    this.fit = BoxFit.contain,
  });

  final String path;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final c = context.sw;
    final exists = path.isNotEmpty && File(path).existsSync();
    if (!exists) {
      return ColoredBox(
        color: c.bgSunken,
        child: Center(
          child: Icon(
            LucideIcons.fileImage,
            size: 32,
            color: c.contentTertiary,
          ),
        ),
      );
    }
    return Image.file(
      File(path),
      key: ValueKey(path),
      fit: fit,
      errorBuilder: (_, _, _) => ColoredBox(
        color: c.bgSunken,
        child: Center(
          child: Icon(
            LucideIcons.fileImage,
            size: 32,
            color: c.contentTertiary,
          ),
        ),
      ),
    );
  }
}
