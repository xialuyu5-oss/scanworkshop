import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/document_repository.dart';
import '../../engine/engine_provider.dart';
import '../../engine/scan_engine.dart';
import '../ocr/ocr_service.dart';

/// Factory for the temporary directory exports are first written to.
final exportTempDirectoryProvider = Provider<Future<Directory> Function()>(
  (ref) => getTemporaryDirectory,
);

/// Provides the document export service.
final exportServiceProvider = Provider<ExportService>((ref) {
  return ExportService(
    engine: ref.watch(scanEngineProvider),
    repository: ref.watch(documentRepositoryProvider),
    ocrService: ref.watch(ocrServiceProvider),
    tempDirectoryProvider: ref.watch(exportTempDirectoryProvider),
  );
});

/// Output formats supported by the export sheet.
enum ExportFormat {
  pdf,
  jpg,
  png,
}

/// Export size / compression preset shared across PDF, JPG, PNG and long-image
/// exports.
enum ExportCompression {
  /// Keep stored dimensions and JPEG encoding untouched where possible.
  original(maxLongEdge: null, jpegQuality: null),

  /// Cap each page's long edge at 2000 px and re-encode JPEG at quality 82.
  balanced(maxLongEdge: 2000, jpegQuality: 82),

  /// Cap each page's long edge at 1200 px and re-encode JPEG at quality 68.
  compact(maxLongEdge: 1200, jpegQuality: 68);

  const ExportCompression({
    required this.maxLongEdge,
    required this.jpegQuality,
  });

  /// Maximum long edge in pixels applied per page, or `null` for no cap.
  final int? maxLongEdge;

  /// JPEG recompression quality (1..=100), or `null` to preserve stored JPEG.
  final int? jpegQuality;
}

/// One materialised export file in the temporary directory.
class ExportFile {
  const ExportFile({
    required this.path,
    required this.fileName,
    required this.mimeType,
    required this.sizeBytes,
  });

  final String path;
  final String fileName;
  final String mimeType;
  final int sizeBytes;
}

/// Files and summary information produced by one export operation.
class ExportResult {
  const ExportResult({
    required this.files,
    required this.pageCount,
    required this.sizeBytes,
    required this.title,
    required this.format,
    this.verifyBeforeDelivery,
  });

  final List<ExportFile> files;
  final int pageCount;
  final int sizeBytes;
  final String title;
  final ExportFormat format;

  /// Rechecks the exported pages after a platform dialog or other delay.
  final Future<void> Function()? verifyBeforeDelivery;
}

/// Removes path separators and other characters that are invalid in file names.
String sanitizeExportFileName(String input, {String fallback = 'document'}) {
  var value = input
      .trim()
      .replaceAll(RegExp(r'[\\/:*?"<>|\r\n]+'), '-')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  while (value.endsWith('.')) {
    value = value.substring(0, value.length - 1).trim();
  }
  if (value.isEmpty) value = fallback;
  if (value.length > 80) value = value.substring(0, 80).trim();
  return value.isEmpty ? fallback : value;
}

/// Formats the PDF date body expected by the core, including the local offset.
String formatPdfCreationDate(DateTime value) {
  final local = value.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  final offset = local.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final hours = offset.inHours.abs();
  final minutes = offset.inMinutes.abs() % 60;
  return '${local.year}${two(local.month)}${two(local.day)}'
      '${two(local.hour)}${two(local.minute)}${two(local.second)}'
      '$sign${two(hours)}\'${two(minutes)}\'';
}

/// Builds PDF, JPG, PNG, long-image and TXT exports in the temporary directory.
class ExportService {
  ExportService({
    required ScanEngine engine,
    required DocumentRepository repository,
    required OcrService ocrService,
    required Future<Directory> Function() tempDirectoryProvider,
  }) : this._(
         engine: engine,
         repository: repository,
         ocrService: ocrService,
         tempDirectoryProvider: tempDirectoryProvider,
       );

  ExportService._({
    required this._engine,
    required this._repository,
    required this._ocrService,
    required this._tempDirectoryProvider,
  });

  final ScanEngine _engine;
  final DocumentRepository _repository;
  final OcrService _ocrService;
  final Future<Directory> Function() _tempDirectoryProvider;

  /// Builds a PDF. When [includeTextLayer] is on, missing page text is
  /// recognised first and stored in the document.
  Future<ExportResult> exportPdf({
    required int documentId,
    required String fileName,
    required PdfPageSize pageSize,
    required bool includeTextLayer,
    ExportCompression compression = ExportCompression.original,
    void Function(OcrProgress progress)? onProgress,
  }) async {
    final document = await _documentWithOptionalRecognition(
      documentId,
      recogniseMissingText: includeTextLayer,
      onProgress: onProgress,
    );
    final baseName = _baseName(fileName, 'pdf');
    return _writeExport(document, ExportFormat.pdf, (directory) async {
      final outputPath = p.join(directory.path, '$baseName.pdf');

      final pages = document.pages
          .map(
            (page) => PdfPageSpec(
              imagePath: page.pagePath,
              sheet: page.draft.printedSheet,
              content: page.draft.printedContent,
              lines: includeTextLayer
                  ? page.ocrLines ?? const <OcrLine>[]
                  : const <OcrLine>[],
              bilevel: page.draft.filter == ScanFilter.blackWhite,
            ),
          )
          .toList(growable: false);

      await _engine.exportPdf(
        pages: pages,
        options: PdfExportOptions(
          pageSize: pageSize,
          marginPt: 0,
          title: document.title,
          creationDate: formatPdfCreationDate(DateTime.now()),
          maxLongEdge: compression.maxLongEdge,
          jpegQuality: compression.jpegQuality,
        ),
        outputPath: outputPath,
      );

      final file = await _exportFile(outputPath, 'application/pdf');
      return [file];
    });
  }

  /// Exports every page image as JPG files into a temporary directory.
  ///
  /// [ExportCompression.original] copies stored JPEGs untouched; smaller
  /// presets downscale and re-encode through the core engine.
  Future<ExportResult> exportJpg({
    required int documentId,
    required String fileName,
    ExportCompression compression = ExportCompression.original,
  }) => _exportPageImages(
    documentId,
    fileName,
    compression,
    ExportImageFormat.jpg,
  );

  /// Exports every page image as lossless PNG files into a temporary directory.
  Future<ExportResult> exportPng({
    required int documentId,
    required String fileName,
    ExportCompression compression = ExportCompression.original,
  }) => _exportPageImages(
    documentId,
    fileName,
    compression,
    ExportImageFormat.png,
  );

  Future<ExportResult> _exportPageImages(
    int documentId,
    String fileName,
    ExportCompression compression,
    ExportImageFormat imageFormat,
  ) async {
    final document = await _requireDocument(documentId);
    final isJpg = imageFormat == ExportImageFormat.jpg;
    final extension = isJpg ? 'jpg' : 'png';
    final baseName = _baseName(fileName, extension);
    return _writeExport(document, isJpg ? ExportFormat.jpg : ExportFormat.png, (
      directory,
    ) async {
      final files = <ExportFile>[];
      for (var i = 0; i < document.pages.length; i++) {
        final page = document.pages[i];
        final name =
            '${baseName}_${(i + 1).toString().padLeft(3, '0')}.$extension';
        final path = p.join(directory.path, name);
        if (isJpg && compression == ExportCompression.original) {
          await File(page.pagePath).copy(path);
        } else {
          await _engine.exportPageImage(
            inputPath: page.pagePath,
            outputPath: path,
            format: imageFormat,
            maxLongEdge: compression.maxLongEdge,
            jpegQuality: isJpg ? compression.jpegQuality! : 92,
          );
        }
        files.add(await _exportFile(path, isJpg ? 'image/jpeg' : 'image/png'));
      }
      return files;
    });
  }


  Future<DocumentDetail> _documentWithOptionalRecognition(
    int documentId, {
    required bool recogniseMissingText,
    void Function(OcrProgress progress)? onProgress,
  }) async {
    final document = await _requireDocument(documentId);
    final missingText = document.pages.any((page) => page.ocrText == null);
    if (recogniseMissingText && missingText) {
      await _ocrService.recognizeDocument(documentId, onProgress: onProgress);
      return _requireSamePages(document);
    }
    return document;
  }

  Future<DocumentDetail> _requireDocument(int documentId) async {
    final document = await _repository.getDocument(documentId);
    if (document == null) throw OcrDocumentMissingException(documentId);
    return document;
  }

  Future<DocumentDetail> _requireSamePages(DocumentDetail snapshot) async {
    final current = await _repository.getDocument(snapshot.id);
    List<(int, int)> versions(DocumentDetail doc) => [
      for (final page in doc.pages) (page.id, page.imageVersion),
    ];
    if (current == null || !listEquals(versions(snapshot), versions(current))) {
      throw StateError('Document pages changed during export');
    }
    return current;
  }

  Future<ExportResult> _writeExport(
    DocumentDetail document,
    ExportFormat format,
    Future<List<ExportFile>> Function(Directory directory) write,
  ) async {
    final tempRoot = await _tempDirectoryProvider();
    final directory = await tempRoot.createTemp('scanworkshop_export_');
    // The directory belongs to this operation, including partial encoder output.
    Future<T> discardOnFailure<T>(Future<T> Function() action) async {
      try {
        return await action();
      } catch (_) {
        if (await directory.exists()) await directory.delete(recursive: true);
        rethrow;
      }
    }

    final files = await discardOnFailure(() => write(directory));
    Future<void> verify() => discardOnFailure(() async {
      await _requireSamePages(document);
    });
    await verify();
    return ExportResult(
      files: files,
      pageCount: document.pages.length,
      sizeBytes: files.fold<int>(0, (sum, file) => sum + file.sizeBytes),
      title: document.title,
      format: format,
      verifyBeforeDelivery: verify,
    );
  }

  Future<ExportFile> _exportFile(String path, String mimeType) async {
    final file = File(path);
    return ExportFile(
      path: path,
      fileName: p.basename(path),
      mimeType: mimeType,
      sizeBytes: await file.length(),
    );
  }

  String _baseName(String input, String extension) {
    var value = sanitizeExportFileName(input);
    final suffix = '.$extension';
    if (value.toLowerCase().endsWith(suffix)) {
      value = value.substring(0, value.length - suffix.length);
    }
    return sanitizeExportFileName(value);
  }
}
