import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../engine/scan_engine.dart';
import '../l10n/app_localizations.dart';

/// Formats a byte count into a short human-readable string (e.g. `1.2 MB`).
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(kb < 10 ? 1 : 0)} KB';
  final mb = kb / 1024;
  if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
  final gb = mb / 1024;
  return '${gb.toStringAsFixed(2)} GB';
}

/// Formats a document timestamp as "Today 14:32", "Yesterday 09:10", or a date.
String formatDocumentTimestamp(
  BuildContext context,
  DateTime value, {
  DateTime? now,
}) {
  final l10n = AppLocalizations.of(context);
  final current = now ?? DateTime.now();
  final local = value.toLocal();
  final today = DateTime(current.year, current.month, current.day);
  final date = DateTime(local.year, local.month, local.day);
  final diffDays = today.difference(date).inDays;
  final timeStr = DateFormat('HH:mm').format(local);

  if (diffDays == 0) return l10n.libraryToday(timeStr);
  if (diffDays == 1) return l10n.libraryYesterday(timeStr);
  if (local.year == current.year) {
    return DateFormat('MM-dd').format(local);
  }
  return DateFormat('yyyy-MM-dd').format(local);
}

/// Builds a localised dated default document title (e.g. `扫描 2026-12-05 14:32`).
String defaultDocumentTitle(AppLocalizations l10n, [DateTime? at]) {
  final dt = (at ?? DateTime.now()).toLocal();
  final stamp = DateFormat('yyyy-MM-dd HH:mm').format(dt);
  return '${l10n.shellDefaultDocTitlePrefix} $stamp';
}

/// Localised display label for a [ScanFilter].
String localizedFilterName(AppLocalizations l10n, ScanFilter filter) =>
    switch (filter) {
      ScanFilter.original => l10n.documentFilterOriginal,
      ScanFilter.enhance => l10n.documentFilterEnhance,
      ScanFilter.lighten => l10n.documentFilterLighten,
      ScanFilter.grayscale => l10n.documentFilterGrayscale,
      ScanFilter.blackWhite => l10n.documentFilterBlackWhite,
    };

/// Display label for a [PdfPageSize].
String localizedPdfPageSize(AppLocalizations l10n, PdfPageSize size) =>
    switch (size) {
      PdfPageSize.fitImage => l10n.settingsPageSizeFitImage,
      PdfPageSize.a3 => 'A3',
      PdfPageSize.a4 => 'A4',
      PdfPageSize.a5 => 'A5',
      PdfPageSize.b5 => 'B5',
      PdfPageSize.letter => 'Letter',
      PdfPageSize.legal => 'Legal',
    };
