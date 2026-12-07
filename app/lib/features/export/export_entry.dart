import 'package:flutter/material.dart';

import '../../ui/tokens.dart';
import 'export_sheet.dart';

/// Entry point of the export feature. Signature is a contract.
///
/// Shows the export sheet (PDF / searchable PDF / JPEG / text, page size,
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
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
      ),
      child: ExportSheet(documentId: documentId),
    ),
  );
}
