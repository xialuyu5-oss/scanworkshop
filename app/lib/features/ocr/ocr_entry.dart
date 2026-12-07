import 'package:flutter/material.dart';

import 'ocr_text_screen.dart';

/// Entry point of the text recognition feature. Signature is a contract.
///
/// Opens the recognised text of a document (running recognition first when a
/// page has none yet). [pageId] scrolls to that page.
Future<void> openOcrText(
  BuildContext context, {
  required int documentId,
  int? pageId,
}) async {
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) =>
          OcrTextScreen(documentId: documentId, initialPageId: pageId),
    ),
  );
}
