import 'package:file_selector/file_selector.dart';

import '../data/import_service.dart';

/// Builds the cross-platform type group for images supported by import.
///
/// Extensions, MIME types, and UTIs all come from [supportedImageFormats] in
/// `import_service.dart` so the picker and the Rust decoder stay in sync.
XTypeGroup scanImageTypeGroup(String label) {
  return XTypeGroup(
    label: label,
    extensions: supportedImageExtensions.toList(growable: false),
    mimeTypes: supportedImageMimeTypes,
    uniformTypeIdentifiers: supportedImageUtis,
  );
}

/// Builds the cross-platform type group for PDF documents.
XTypeGroup pdfTypeGroup(String label) {
  return XTypeGroup(
    label: label,
    extensions: const ['pdf'],
    mimeTypes: const ['application/pdf'],
    uniformTypeIdentifiers: const ['com.adobe.pdf'],
  );
}
