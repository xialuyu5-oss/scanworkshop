import 'dart:typed_data';

import '../src/rust/api/scan.dart' as bridge;
import 'scan_engine.dart';

/// [ScanEngine] backed by the Rust core through flutter_rust_bridge.
/// `RustLib.init()` must have completed before the first call.
class RustScanEngine implements ScanEngine {
  const RustScanEngine();

  @override
  Future<ImageInfo> importImage({
    required String inputPath,
    required String outputPath,
    int? maxLongEdge,
    int jpegQuality = 92,
  }) =>
      bridge.importImage(
        inputPath: inputPath,
        outputPath: outputPath,
        maxLongEdge: maxLongEdge,
        jpegQuality: jpegQuality,
      );

  @override
  Future<ScanDetection?> detectDocument(String imagePath) =>
      bridge.detectDocument(imagePath: imagePath);

  @override
  Future<ScanDetection?> detectDocumentLuma({
    required Uint8List luma,
    required int width,
    required int height,
    required int rowStride,
  }) =>
      bridge.detectDocumentLuma(luma: luma, width: width, height: height, rowStride: rowStride);

  @override
  Future<ImageInfo> renderPage({
    required String inputPath,
    required PageRecipe recipe,
    required String outputPath,
    int jpegQuality = 88,
    String? thumbnailPath,
    int thumbnailLongEdge = 400,
  }) =>
      bridge.renderPage(
        inputPath: inputPath,
        recipe: recipe,
        outputPath: outputPath,
        jpegQuality: jpegQuality,
        thumbnailPath: thumbnailPath,
        thumbnailLongEdge: thumbnailLongEdge,
      );

  @override
  Future<Uint8List> renderPreview({
    required String inputPath,
    required PageRecipe recipe,
    int maxLongEdge = 1200,
  }) =>
      bridge.renderPreview(inputPath: inputPath, recipe: recipe, maxLongEdge: maxLongEdge);


  @override
  Future<ImageInfo> exportPageImage({
    required String inputPath,
    required String outputPath,
    required ExportImageFormat format,
    int? maxLongEdge,
    int jpegQuality = 85,
  }) =>
      bridge.exportPageImage(
        inputPath: inputPath,
        outputPath: outputPath,
        format: format,
        maxLongEdge: maxLongEdge,
        jpegQuality: jpegQuality,
      );


  @override
  Future<void> loadOcr(String modelsDir) => bridge.ocrLoad(modelsDir: modelsDir);

  @override
  bool get isOcrLoaded => bridge.ocrIsLoaded();

  @override
  Future<List<OcrLine>> recognize(String imagePath) => bridge.ocrRecognize(imagePath: imagePath);

  @override
  Future<void> exportPdf({
    required List<PdfPageSpec> pages,
    required PdfExportOptions options,
    required String outputPath,
  }) =>
      bridge.exportPdf(pages: pages, options: options, outputPath: outputPath);

  @override
  Future<int> pdfPageCount(String pdfPath) => bridge.pdfPageCount(pdfPath: pdfPath);

}
