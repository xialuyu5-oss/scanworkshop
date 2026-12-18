import 'dart:math' as math;

import 'card_sheet_format.dart';
import 'scan_engine.dart';

/// Width/height of the unrotated crop, in source-corner order.
enum CropPaper {
  auto(null),
  a4Portrait(210 / 297),
  a4Landscape(297 / 210),
  letterPortrait(8.5 / 11),
  letterLandscape(11 / 8.5),
  id1Landscape(85.60 / 53.98),
  id1Portrait(53.98 / 85.60);

  const CropPaper(this.aspect);
  final double? aspect;
}

/// Initial crop feedback in review, not part of the stored image recipe.
enum CropReview { automatic, inferred, fullImage }

/// How one source photo becomes a page: where the page is, how it is turned
/// and which look it gets. This is what the capture / crop / filter flow hands
/// to the document repository, and what is stored to re-edit a page later.
class PageDraft {
  const PageDraft({
    required this.sourcePath,
    this.quad = fullQuad,
    this.cropReview,
    this.suggestedCrop,
    this.paper = CropPaper.auto,
    this.sheetOptions,
    this.sheetCardCount = 1,
    this.rotation = ScanRotation.deg0,
    this.filter = ScanFilter.original,
    this.brightness = 0,
    this.contrast = 0,
  });

  /// Full-frame working source, before cropping or filtering. Import may re-encode it.
  final String sourcePath;

  /// Page outline, normalised to the source image.
  final ScanQuad quad;
  final CropReview? cropReview;

  /// Still-image corners for review only, never rendered until confirmed.
  final ScanQuad? suggestedCrop;
  final CropPaper paper;

  /// Original layout of an intact composed sheet, before page rotation.
  final CardSheetOptions? sheetOptions;

  final int sheetCardCount;

  SheetSize? get printedSheet => _oriented(sheetOptions?.sheet);

  SheetSize? get printedContent {
    final options = sheetOptions;
    if (options == null) return null;
    final size = cardSizeMm(options)!;
    return _oriented(
      SheetSize(
        widthMm: math.max(size.widthMm, size.heightMm),
        heightMm:
            sheetCardCount * math.min(size.widthMm, size.heightMm) +
            (sheetCardCount - 1) * options.gapMm,
      ),
    );
  }

  SheetSize? _oriented(SheetSize? sheet) {
    if (sheet == null || quad != fullQuad || paper != CropPaper.auto) {
      return null;
    }
    return switch (rotation) {
      ScanRotation.deg90 || ScanRotation.deg270 => SheetSize(
        widthMm: sheet.heightMm,
        heightMm: sheet.widthMm,
      ),
      _ => sheet,
    };
  }

  final ScanRotation rotation;
  final ScanFilter filter;

  /// -1.0..=1.0
  final double brightness;

  /// -1.0..=1.0
  final double contrast;

  /// Keep the crop suggestion only for a byte-identical copy of this source.
  PageDraft atSourceCopy(String path) => PageDraft(
    sourcePath: path,
    quad: quad,
    cropReview: cropReview,
    suggestedCrop: suggestedCrop,
    paper: paper,
    sheetOptions: sheetOptions,
    sheetCardCount: sheetCardCount,
    rotation: rotation,
    filter: filter,
    brightness: brightness,
    contrast: contrast,
  );

  PageDraft copyWith({
    String? sourcePath,
    ScanQuad? quad,
    CropPaper? paper,
    ScanRotation? rotation,
    ScanFilter? filter,
    double? brightness,
    double? contrast,
  }) {
    final sameSource = sourcePath == null || sourcePath == this.sourcePath;
    final keepReview = sameSource && quad == null;
    return PageDraft(
      sourcePath: sourcePath ?? this.sourcePath,
      quad: quad ?? this.quad,
      cropReview: keepReview ? cropReview : null,
      suggestedCrop: keepReview ? suggestedCrop : null,
      paper: paper ?? this.paper,
      sheetCardCount: sheetCardCount,
      sheetOptions: sameSource ? sheetOptions : null,
      rotation: rotation ?? this.rotation,
      filter: filter ?? this.filter,
      brightness: brightness ?? this.brightness,
      contrast: contrast ?? this.contrast,
    );
  }

  PageRecipe toRecipe({int? maxLongEdge}) => PageRecipe(
    quad: quad == fullQuad ? null : quad,
    rotation: rotation,
    aspectRatio: paper.aspect,
    filter: filter,
    brightness: brightness,
    contrast: contrast,
    sharpen: 0,
    maxLongEdge: maxLongEdge,
  );
}
