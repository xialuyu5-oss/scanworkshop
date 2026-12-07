import 'dart:typed_data';

import '../src/rust/api/scan.dart' as bridge;

export '../src/rust/api/scan.dart'
    show
        ExportImageFormat,
        SheetSize,
        ImageInfo,
        OcrLine,
        PageRecipe,
        PdfExportOptions,
        PdfPageSize,
        PdfPageSpec,
        ScanDetection,
        ScanFilter,
        ScanPoint,
        ScanQuad,
        ScanRotation;

/// The on-device scan core as the app sees it. Everything runs locally and
/// off the UI thread; nothing here touches the network.
///
/// Quads are normalised (0..1 of image width / height), so one quad is valid
/// for the original photo and for any downscaled copy of it.
abstract interface class ScanEngine {
  /// Decodes any supported image, applies EXIF orientation, writes a JPEG.
  Future<bridge.ImageInfo> importImage({
    required String inputPath,
    required String outputPath,
    int? maxLongEdge,
    int jpegQuality = 92,
  });

  Future<bridge.ScanDetection?> detectDocument(String imagePath);

  /// Page outline in a camera preview frame (8-bit luma plane).
  Future<bridge.ScanDetection?> detectDocumentLuma({
    required Uint8List luma,
    required int width,
    required int height,
    required int rowStride,
  });

  /// Renders the finished page (and optionally a thumbnail) to disk.
  Future<bridge.ImageInfo> renderPage({
    required String inputPath,
    required bridge.PageRecipe recipe,
    required String outputPath,
    int jpegQuality = 88,
    String? thumbnailPath,
    int thumbnailLongEdge = 400,
  });

  /// Small JPEG for interactive previews; call it on a downscaled copy.
  Future<Uint8List> renderPreview({
    required String inputPath,
    required bridge.PageRecipe recipe,
    int maxLongEdge = 1200,
  });


  /// Exports one page image as JPG or lossless PNG, optionally capping its
  /// long edge and setting JPEG recompression quality.
  Future<bridge.ImageInfo> exportPageImage({
    required String inputPath,
    required String outputPath,
    required bridge.ExportImageFormat format,
    int? maxLongEdge,
    int jpegQuality = 85,
  });


  Future<void> loadOcr(String modelsDir);
  bool get isOcrLoaded;
  Future<List<bridge.OcrLine>> recognize(String imagePath);

  Future<void> exportPdf({
    required List<bridge.PdfPageSpec> pages,
    required bridge.PdfExportOptions options,
    required String outputPath,
  });
  Future<int> pdfPageCount(String pdfPath);
}

/// The quad covering the whole image.
const fullQuad = bridge.ScanQuad(
  tl: bridge.ScanPoint(x: 0, y: 0),
  tr: bridge.ScanPoint(x: 1, y: 0),
  br: bridge.ScanPoint(x: 1, y: 1),
  bl: bridge.ScanPoint(x: 0, y: 1),
);
