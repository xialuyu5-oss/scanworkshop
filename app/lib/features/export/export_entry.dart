import 'package:flutter/material.dart';

import '../../ui/tokens.dart';
import 'export_sheet.dart';

/// Entry point of the export feature. Signature is a contract.
///
/// Shows the export sheet (PDF / searchable PDF / JPEG / PNG, page size,
/// quality) for the document with [documentId] and performs the export.
Future<void> showExportSheet(
  BuildContext context, {
  required int documentId,
}) async {
  final width = MediaQuery.sizeOf(context).width;
  if (width >= SwBreakpoints.medium) {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        // Reveal the focused field against the final keyboard viewport.
        insetAnimationDuration: Duration.zero,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: SwSpace.s24,
          vertical: SwSpace.s8,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
          child: ExportSheet(documentId: documentId),
        ),
      ),
    );
    return;
  }

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
      ),
      child: ExportSheet(documentId: documentId),
    ),
  );
}
