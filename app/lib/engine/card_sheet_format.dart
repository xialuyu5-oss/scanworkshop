import 'dart:math' as math;

import 'scan_engine.dart' show SheetSize;

// Public-tree note: in the full product these types mirror the
// flutter_rust_bridge generated bindings. The compose endpoints are not
// part of the public feature set, so the generated bindings omit them;
// the plain definitions below keep the shared layout math compiling.
// Field names and semantics are identical to the generated types.

/// Standard or explicitly measured card format.
enum CardType { id1, id3, custom }

/// Physical parameters used to compose a card sheet.
class CardSheetOptions {
  final CardType cardType;
  final SheetSize? customSize;
  final SheetSize sheet;
  final double gapMm;
  final int dpi;

  const CardSheetOptions({
    required this.cardType,
    this.customSize,
    required this.sheet,
    required this.gapMm,
    required this.dpi,
  });

  @override
  bool operator ==(Object other) =>
      other is CardSheetOptions &&
      other.cardType == cardType &&
      other.customSize == customSize &&
      other.sheet == sheet &&
      other.gapMm == gapMm &&
      other.dpi == dpi;

  @override
  int get hashCode => Object.hash(cardType, customSize, sheet, gapMm, dpi);
}

/// Reads the physical fields shared by template files and stored layout metadata.
CardSheetOptions parseCardSheet(Object? json) {
  if (json case {
    'card': {'type': String type},
    'sheet_mm': [num w, num h],
    'gap_mm': num gap,
    'dpi': int dpi,
  }) {
    final cardType = CardType.values.asNameMap()[type];
    final sheet = SheetSize(widthMm: w.toDouble(), heightMm: h.toDouble());
    final pixelsW = w / 25.4 * dpi;
    final pixelsH = h / 25.4 * dpi;
    if (cardType == null ||
        !pixelsW.isFinite ||
        !pixelsH.isFinite ||
        pixelsW < 0.5 ||
        pixelsH < 0.5 ||
        pixelsW > (512 << 20) ||
        pixelsH > (512 << 20) ||
        pixelsW.round() * pixelsH.round() > (512 << 20) ~/ 3 ||
        dpi < 1 ||
        dpi > 0xffffffff ||
        !gap.isFinite ||
        gap < 0 ||
        gap > 3.4e38) {
      throw const FormatException('Invalid card or sheet dimensions');
    }
    SheetSize? custom;
    if (cardType == CardType.custom) {
      if (json case {
        'card': {'width_mm': num width, 'height_mm': num height},
      }) {
        custom = SheetSize(
          widthMm: width.toDouble(),
          heightMm: height.toDouble(),
        );
      } else {
        throw const FormatException('Missing custom card dimensions');
      }
    }
    final options = CardSheetOptions(
      cardType: cardType,
      customSize: custom,
      sheet: sheet,
      gapMm: gap.toDouble(),
      dpi: dpi,
    );
    if (cardsFit(options, 1)) return options;
  }
  throw const FormatException('Invalid card sheet');
}

/// Dimensions of one card before the composer turns its long edge horizontal.
SheetSize? cardSizeMm(CardSheetOptions options) => switch (options.cardType) {
  CardType.id1 => const SheetSize(widthMm: 85.6, heightMm: 53.98),
  CardType.id3 => const SheetSize(widthMm: 125, heightMm: 88),
  CardType.custom => options.customSize,
};

/// Checks the centred stack at the same pixel resolution used for composition.
bool cardsFit(CardSheetOptions options, int count) {
  final card = cardSizeMm(options);
  if (card == null ||
      !card.widthMm.isFinite ||
      !card.heightMm.isFinite ||
      card.widthMm <= 0 ||
      card.heightMm <= 0) {
    return false;
  }
  final w = math.max(card.widthMm, card.heightMm);
  final h = math.min(card.widthMm, card.heightMm);
  if (w > options.sheet.widthMm || h > options.sheet.heightMm) return false;
  int px(double mm) => (mm * options.dpi / 25.4).round();
  // A single centred card uses no gap.
  return count > 0 &&
      px(h) > 0 &&
      (count == 1 ||
          (count * h + (count - 1) * options.gapMm <= options.sheet.heightMm &&
              count * px(h) + (count - 1) * px(options.gapMm) <=
                  px(options.sheet.heightMm)));
}

/// Serializes the layout independently of template files, which may later change.
Map<String, Object?> cardSheetJson(CardSheetOptions options) => {
  'card': {
    'type': options.cardType.name,
    if (options.customSize case final size?) ...{
      'width_mm': size.widthMm,
      'height_mm': size.heightMm,
    },
  },
  'sheet_mm': [options.sheet.widthMm, options.sheet.heightMm],
  'gap_mm': options.gapMm,
  'dpi': options.dpi,
};
