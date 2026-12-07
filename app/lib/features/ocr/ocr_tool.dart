import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/file_type_groups.dart';
import '../../app/formatters.dart';
import '../../data/document_repository.dart';
import '../../data/import_service.dart';
import '../../engine/engine_provider.dart';
import '../../engine/page_draft.dart';
import '../../engine/scan_engine.dart';
import '../../l10n/app_localizations.dart';
import '../capture/scan_flow.dart';
import 'ocr_entry.dart';

/// Camera launcher used by the image-to-text tool. Tests override it.
typedef OcrCameraLauncher = Future<List<PageDraft>?> Function(
  BuildContext context,
);

/// Import launcher used by the image-to-text tool. Tests override it.
typedef OcrImportLauncher = Future<List<PageDraft>?> Function(
  BuildContext context,
  ScanEngine engine,
);

/// Camera flow used by the image-to-text tool.
final ocrCameraLauncherProvider = Provider<OcrCameraLauncher>(
  (ref) => startCameraFlow,
);

/// Import flow used by the image-to-text tool.
final ocrImportLauncherProvider = Provider<OcrImportLauncher>(
  (ref) => _importImagesForOcr,
);

/// Runs the standalone image-to-text tool: capture or import pages, store them
/// as a document, then open the recognition screen which starts recognition.
Future<void> runImageToTextTool(BuildContext context, WidgetRef ref) async {
  final l10n = AppLocalizations.of(context);
  final source = await showModalBottomSheet<_OcrToolSource>(
    context: context,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (cameraCaptureSupported)
            ListTile(
              minTileHeight: 52,
              leading: const Icon(LucideIcons.camera),
              title: Text(l10n.ocrToolUseCamera),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_OcrToolSource.camera),
            ),
          ListTile(
            minTileHeight: 52,
            leading: const Icon(LucideIcons.imagePlus),
            title: Text(l10n.ocrToolPickImages),
            onTap: () => Navigator.of(sheetContext).pop(_OcrToolSource.import),
          ),
        ],
      ),
    ),
  );
  if (source == null || !context.mounted) return;

  List<PageDraft>? drafts;
  try {
    drafts = source == _OcrToolSource.camera
        ? await ref.read(ocrCameraLauncherProvider)(context)
        : await ref.read(ocrImportLauncherProvider)(
            context,
            ref.read(scanEngineProvider),
          );
  } catch (_) {
    drafts = null;
  }
  if (!context.mounted || drafts == null || drafts.isEmpty) return;

  try {
    final documentId = await ref
        .read(documentRepositoryProvider)
        .createDocument(title: defaultDocumentTitle(l10n), drafts: drafts);
    if (!context.mounted) return;
    await openOcrText(context, documentId: documentId);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.commonErrorGeneric)));
    }
  }
}

Future<List<PageDraft>?> _importImagesForOcr(
  BuildContext context,
  ScanEngine engine,
) async {
  final l10n = AppLocalizations.of(context);
  final picked = await openFiles(
    acceptedTypeGroups: [scanImageTypeGroup(l10n.ocrToolPickImages)],
    confirmButtonText: l10n.ocrToolPickImages,
  );
  final paths = picked
      .map((file) => file.path)
      .where((path) => path.isNotEmpty)
      .toList();
  if (paths.isEmpty || !context.mounted) return null;

  final imported = await importImageFiles(engine: engine, inputPaths: paths);
  if (imported.items.isEmpty || !context.mounted) return null;
  return startImportFlow(context, imported.items);
}

enum _OcrToolSource { camera, import }
