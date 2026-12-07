import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import '../engine/page_draft.dart';
import '../engine/scan_engine.dart';

/// Describes one image format supported end-to-end by the file picker and the
/// Rust decoder (`scan-imaging::decode_image`).
class SupportedImageFormat {
  const SupportedImageFormat({
    required this.displayName,
    required this.extensions,
    required this.mimeTypes,
    required this.uniformTypeIdentifiers,
  });

  final String displayName;
  final List<String> extensions;
  final List<String> mimeTypes;
  final List<String> uniformTypeIdentifiers;
}

/// Single source of truth for supported import image formats.
///
/// File pickers (`scanImageTypeGroup`), import validation, and error copy all
/// derive from this list so the UI never advertises formats the Rust decoder
/// cannot read.
///
/// TODO(heic): Add platform-side HEIC/HEIF transcoding (ImageIO / PHPicker on
/// iOS/macOS, ImageDecoder on Android API 28+) and verify with real iPhone
/// originals before adding HEIC/HEIF here. Pure-Rust permissive HEVC decoding
/// is not available.
const List<SupportedImageFormat> supportedImageFormats = [
  SupportedImageFormat(
    displayName: 'JPG',
    extensions: ['jpg', 'jpeg'],
    mimeTypes: ['image/jpeg'],
    uniformTypeIdentifiers: ['public.jpeg'],
  ),
  SupportedImageFormat(
    displayName: 'PNG',
    extensions: ['png'],
    mimeTypes: ['image/png'],
    uniformTypeIdentifiers: ['public.png'],
  ),
  SupportedImageFormat(
    displayName: 'WebP',
    extensions: ['webp'],
    mimeTypes: ['image/webp'],
    uniformTypeIdentifiers: ['org.webmproject.webp'],
  ),
  SupportedImageFormat(
    displayName: 'BMP',
    extensions: ['bmp'],
    mimeTypes: ['image/bmp'],
    uniformTypeIdentifiers: ['com.microsoft.bmp'],
  ),
  SupportedImageFormat(
    displayName: 'TIFF',
    extensions: ['tif', 'tiff'],
    mimeTypes: ['image/tiff'],
    uniformTypeIdentifiers: ['public.tiff'],
  ),
  SupportedImageFormat(
    displayName: 'GIF',
    extensions: ['gif'],
    mimeTypes: ['image/gif'],
    uniformTypeIdentifiers: ['com.compuserve.gif'],
  ),
];

/// Extensions recognised as HEIC/HEIF so import failures can explain why they
/// were rejected even when files arrive via drag-and-drop or unfiltered pickers.
const Set<String> unsupportedHeicExtensions = {'heic', 'heif'};

/// Supported image file extensions for picker-based import.
final Set<String> supportedImageExtensions = {
  for (final format in supportedImageFormats) ...format.extensions,
};

/// Supported image MIME types derived from [supportedImageFormats].
final List<String> supportedImageMimeTypes = [
  for (final format in supportedImageFormats) ...format.mimeTypes,
];

/// Supported Apple UTIs derived from [supportedImageFormats].
final List<String> supportedImageUtis = [
  for (final format in supportedImageFormats) ...format.uniformTypeIdentifiers,
];

/// Human-readable list of supported formats for error copy and hints.
String supportedImageFormatsLabel() =>
    supportedImageFormats.map((format) => format.displayName).join(' / ');

/// Returns `true` when [filePath] has a `.heic` or `.heif` extension.
bool isHeicFilePath(String filePath) {
  final ext = p.extension(filePath).toLowerCase().replaceFirst('.', '');
  return unsupportedHeicExtensions.contains(ext);
}

/// Progress update emitted during multi-file or multi-page imports.
class ImportProgress {
  const ImportProgress({
    required this.completed,
    required this.total,
    required this.currentName,
  });

  final int completed;
  final int total;
  final String currentName;

  double? get fraction => total > 0 ? completed / total : null;
}

/// Cancellation handle checked between files and PDF pages during import.
class ImportCancelToken {
  bool _cancelled = false;
  PdfPageRenderCancellationToken? _activePdfToken;

  bool get isCancelled => _cancelled;

  void attachPdfToken(PdfPageRenderCancellationToken? token) {
    _activePdfToken = token;
    if (_cancelled && token != null) {
      token.cancel();
    }
  }

  void cancel() {
    _cancelled = true;
    _activePdfToken?.cancel();
  }
}

/// Result of importing a batch of images or PDFs.
class ImportBatchResult<T> {
  const ImportBatchResult({
    required this.items,
    required this.failedFiles,
    required this.cancelled,
    this.unsupportedHeicFiles = const [],
  });

  final List<T> items;
  final List<String> failedFiles;
  final bool cancelled;
  final List<String> unsupportedHeicFiles;
}

/// Normalises selected image files into JPEG copies in a temporary directory
/// via [ScanEngine.importImage].
Future<ImportBatchResult<String>> importImageFiles({
  required ScanEngine engine,
  required List<String> inputPaths,
  ImportCancelToken? cancelToken,
  void Function(ImportProgress progress)? onProgress,
  Future<Directory> Function()? tempDirProvider,
}) async {
  final tempRoot = await (tempDirProvider ?? getTemporaryDirectory)();
  final batchDir = Directory(
    p.join(
      tempRoot.path,
      'scanworkshop_import_${DateTime.now().microsecondsSinceEpoch}',
    ),
  );
  await batchDir.create(recursive: true);

  final imported = <String>[];
  final failed = <String>[];
  final unsupportedHeic = <String>[];

  for (var i = 0; i < inputPaths.length; i++) {
    if (cancelToken?.isCancelled ?? false) {
      return ImportBatchResult(
        items: imported,
        failedFiles: failed,
        cancelled: true,
        unsupportedHeicFiles: unsupportedHeic,
      );
    }

    final inputPath = inputPaths[i];
    final name = p.basename(inputPath);
    onProgress?.call(
      ImportProgress(completed: i, total: inputPaths.length, currentName: name),
    );

    if (isHeicFilePath(inputPath)) {
      failed.add(name);
      unsupportedHeic.add(name);
      continue;
    }

    final outPath = p.join(batchDir.path, 'img_${i + 1}.jpg');
    try {
      await engine.importImage(
        inputPath: inputPath,
        outputPath: outPath,
        jpegQuality: 92,
      );
      imported.add(outPath);
    } catch (_) {
      failed.add(name);
    }
  }

  onProgress?.call(
    ImportProgress(
      completed: inputPaths.length,
      total: inputPaths.length,
      currentName: '',
    ),
  );

  return ImportBatchResult(
    items: imported,
    failedFiles: failed,
    cancelled: cancelToken?.isCancelled ?? false,
    unsupportedHeicFiles: unsupportedHeic,
  );
}

/// Renders pages from one or more PDF files at ~200 dpi (long edge capped at
/// 2400 px) into JPEG drafts with [fullQuad] and [ScanFilter.original].
Future<ImportBatchResult<PageDraft>> importPdfFiles({
  required ScanEngine engine,
  required List<String> pdfPaths,
  ImportCancelToken? cancelToken,
  void Function(ImportProgress progress)? onProgress,
  Future<Directory> Function()? tempDirProvider,
}) async {
  await pdfrxFlutterInitialize();

  final tempRoot = await (tempDirProvider ?? getTemporaryDirectory)();
  final batchDir = Directory(
    p.join(
      tempRoot.path,
      'scanworkshop_pdf_${DateTime.now().microsecondsSinceEpoch}',
    ),
  );
  await batchDir.create(recursive: true);

  final drafts = <PageDraft>[];
  final failed = <String>[];

  for (var f = 0; f < pdfPaths.length; f++) {
    if (cancelToken?.isCancelled ?? false) {
      return ImportBatchResult(
        items: drafts,
        failedFiles: failed,
        cancelled: true,
      );
    }

    final pdfPath = pdfPaths[f];
    final fileName = p.basename(pdfPath);
    PdfDocument? doc;
    try {
      doc = await PdfDocument.openFile(pdfPath);
      final pages = doc.pages;
      final totalPages = pages.length;

      for (var i = 0; i < totalPages; i++) {
        if (cancelToken?.isCancelled ?? false) {
          return ImportBatchResult(
            items: drafts,
            failedFiles: failed,
            cancelled: true,
          );
        }

        onProgress?.call(
          ImportProgress(
            completed: i,
            total: totalPages,
            currentName: '$fileName (${i + 1}/$totalPages)',
          ),
        );

        final page = pages[i];
        final size = computePdfRenderSize(page.width, page.height);
        final renderToken = page.createCancellationToken();
        cancelToken?.attachPdfToken(renderToken);

        PdfImage? pdfImage;
        ui.Image? uiImage;
        final pngPath = p.join(batchDir.path, 'pdf_${f}_p_${i + 1}.png');
        final jpgPath = p.join(batchDir.path, 'pdf_${f}_p_${i + 1}.jpg');

        try {
          pdfImage = await page.render(
            fullWidth: size.$1.toDouble(),
            fullHeight: size.$2.toDouble(),
            backgroundColor: 0xFFFFFFFF,
            cancellationToken: renderToken,
          );
          if (pdfImage == null || (cancelToken?.isCancelled ?? false)) {
            if (cancelToken?.isCancelled ?? false) {
              return ImportBatchResult(
                items: drafts,
                failedFiles: failed,
                cancelled: true,
              );
            }
            throw StateError('Failed to render page ${i + 1}');
          }

          uiImage = await pdfImage.createImage();
          final pngData = await uiImage.toByteData(
            format: ui.ImageByteFormat.png,
          );
          if (pngData == null) {
            throw StateError('Failed to encode rendered page ${i + 1}');
          }
          await File(pngPath).writeAsBytes(pngData.buffer.asUint8List());

          await engine.importImage(
            inputPath: pngPath,
            outputPath: jpgPath,
            maxLongEdge: 2400,
            jpegQuality: 92,
          );

          drafts.add(
            PageDraft(
              sourcePath: jpgPath,
              quad: fullQuad,
              filter: ScanFilter.original,
            ),
          );
        } finally {
          cancelToken?.attachPdfToken(null);
          uiImage?.dispose();
          pdfImage?.dispose();
          try {
            final tmp = File(pngPath);
            if (await tmp.exists()) await tmp.delete();
          } on FileSystemException {
            // Best-effort cleanup.
          }
        }
      }
    } catch (_) {
      failed.add(fileName);
    } finally {
      await doc?.dispose();
    }
  }

  return ImportBatchResult(
    items: drafts,
    failedFiles: failed,
    cancelled: cancelToken?.isCancelled ?? false,
  );
}

/// Computes target pixel dimensions at 200 dpi (from 72 pt/in), capping the
/// long edge at [maxLongEdge] (default 2400 px).
(int width, int height) computePdfRenderSize(
  double widthPt,
  double heightPt, {
  double dpi = 200,
  int maxLongEdge = 2400,
}) {
  final scale = dpi / 72.0;
  var w = (widthPt * scale).round().clamp(1, 100000);
  var h = (heightPt * scale).round().clamp(1, 100000);
  final longest = math.max(w, h);
  if (longest > maxLongEdge) {
    final factor = maxLongEdge / longest;
    w = (w * factor).round().clamp(1, maxLongEdge);
    h = (h * factor).round().clamp(1, maxLongEdge);
  }
  return (w, h);
}
