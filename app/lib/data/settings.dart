import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../engine/scan_engine.dart';
import 'database.dart';

/// Language preference stored in settings.
enum AppLanguage {
  system,
  zh,
  en,
  ja;

  /// Returns the forced [Locale], or `null` when following the system locale.
  Locale? get locale => switch (this) {
        AppLanguage.system => null,
        AppLanguage.zh => const Locale('zh'),
        AppLanguage.en => const Locale('en'),
        AppLanguage.ja => const Locale('ja'),
      };
}

/// JPEG quality preset used when rendering stored pages.
enum PageJpegQuality {
  high(92),
  standard(85),
  small(70);

  const PageJpegQuality(this.quality);

  /// Quality value passed to `ScanEngine.renderPage` (0..100).
  final int quality;
}

/// Camera capture resolution preset.
///
/// Flutter's `camera` plugin (including `camera_android_camerax`) applies one
/// `ResolutionPreset` to Preview, ImageCapture, and ImageAnalysis, falling back
/// to a lower supported resolution when the target is unavailable.
enum CaptureResolution {
  /// Space-saving: 720p (1280×720 target, `ResolutionPreset.high`).
  compact(targetWidth: 1280, targetHeight: 720),

  /// Standard: 1080p (1920×1080 target, `ResolutionPreset.veryHigh`).
  standard(targetWidth: 1920, targetHeight: 1080),

  /// High definition: up to 4K (3840×2160 target, `ResolutionPreset.ultraHigh`,
  /// falling back to 1080p / 720p if unsupported).
  high(targetWidth: 3840, targetHeight: 2160);

  const CaptureResolution({
    required this.targetWidth,
    required this.targetHeight,
  });

  final int targetWidth;
  final int targetHeight;
}

/// Library document display mode.
enum LibraryViewMode { list, grid }

/// Persisted user preferences.
@immutable
class AppSettings {
  const AppSettings({
    this.language = AppLanguage.system,
    this.themeMode = ThemeMode.system,
    this.defaultFilter = ScanFilter.original,
    this.captureResolution = CaptureResolution.standard,
    this.jpegQuality = PageJpegQuality.standard,
    this.defaultPdfPageSize = PdfPageSize.a4,
    this.autoRecognizeText = true,
    this.libraryViewMode = LibraryViewMode.list,
  });

  final AppLanguage language;
  final ThemeMode themeMode;
  final ScanFilter defaultFilter;
  final CaptureResolution captureResolution;
  final PageJpegQuality jpegQuality;
  final PdfPageSize defaultPdfPageSize;
  final bool autoRecognizeText;
  final LibraryViewMode libraryViewMode;

  AppSettings copyWith({
    AppLanguage? language,
    ThemeMode? themeMode,
    ScanFilter? defaultFilter,
    CaptureResolution? captureResolution,
    PageJpegQuality? jpegQuality,
    PdfPageSize? defaultPdfPageSize,
    bool? autoRecognizeText,
    LibraryViewMode? libraryViewMode,
  }) =>
      AppSettings(
        language: language ?? this.language,
        themeMode: themeMode ?? this.themeMode,
        defaultFilter: defaultFilter ?? this.defaultFilter,
        captureResolution: captureResolution ?? this.captureResolution,
        jpegQuality: jpegQuality ?? this.jpegQuality,
        defaultPdfPageSize: defaultPdfPageSize ?? this.defaultPdfPageSize,
        autoRecognizeText: autoRecognizeText ?? this.autoRecognizeText,
        libraryViewMode: libraryViewMode ?? this.libraryViewMode,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppSettings &&
          language == other.language &&
          themeMode == other.themeMode &&
          defaultFilter == other.defaultFilter &&
          captureResolution == other.captureResolution &&
          jpegQuality == other.jpegQuality &&
          defaultPdfPageSize == other.defaultPdfPageSize &&
          autoRecognizeText == other.autoRecognizeText &&
          libraryViewMode == other.libraryViewMode;

  @override
  int get hashCode => Object.hash(
        language,
        themeMode,
        defaultFilter,
        captureResolution,
        jpegQuality,
        defaultPdfPageSize,
        autoRecognizeText,
        libraryViewMode,
      );
}

/// Keys used in the `settings` SQLite table.
abstract final class SettingKeys {
  static const language = 'language';
  static const themeMode = 'themeMode';
  static const defaultFilter = 'defaultFilter';
  static const captureResolution = 'captureResolution';
  static const jpegQuality = 'jpegQuality';
  static const defaultPdfPageSize = 'defaultPdfPageSize';
  static const autoRecognizeText = 'autoRecognizeText';
  static const libraryViewMode = 'libraryViewMode';
}

AppSettings _parseSettings(Map<String, String> map) {
  return AppSettings(
    language: _enumByName(AppLanguage.values, map[SettingKeys.language]) ??
        AppLanguage.system,
    themeMode: _enumByName(ThemeMode.values, map[SettingKeys.themeMode]) ??
        ThemeMode.system,
    defaultFilter:
        _enumByName(ScanFilter.values, map[SettingKeys.defaultFilter]) ??
            const AppSettings().defaultFilter,
    captureResolution: _enumByName(
          CaptureResolution.values,
          map[SettingKeys.captureResolution],
        ) ??
        CaptureResolution.standard,
    jpegQuality: _parseQuality(map[SettingKeys.jpegQuality]),
    defaultPdfPageSize:
        _enumByName(PdfPageSize.values, map[SettingKeys.defaultPdfPageSize]) ??
            PdfPageSize.a4,
    autoRecognizeText: _parseBool(
      map[SettingKeys.autoRecognizeText],
      defaultValue: true,
    ),
    libraryViewMode: _enumByName(
          LibraryViewMode.values,
          map[SettingKeys.libraryViewMode],
        ) ??
        LibraryViewMode.list,
  );
}

/// The only file eligible for Android Auto Backup.
const androidPreferencesFileName = 'preferences.json';

Map<String, String> _backupValues(AppSettings settings) => {
  SettingKeys.language: settings.language.name,
  SettingKeys.themeMode: settings.themeMode.name,
  SettingKeys.defaultFilter: settings.defaultFilter.name,
  SettingKeys.jpegQuality: settings.jpegQuality.name,
  SettingKeys.defaultPdfPageSize: settings.defaultPdfPageSize.name,
  SettingKeys.autoRecognizeText: settings.autoRecognizeText.toString(),
  SettingKeys.libraryViewMode: settings.libraryViewMode.name,
};

/// Reads local preferences and, on Android, restores or refreshes the
/// versioned backup of known enum and boolean values.
Future<AppSettings> readSettingsFromDb(
  AppDatabase db, {
  File? backupFile,
}) async {
  if (backupFile == null && Platform.isAndroid) {
    final support = await getApplicationSupportDirectory();
    backupFile = File(p.join(support.path, androidPreferencesFileName));
  }
  final file = backupFile;
  Future<AppSettings> read() async {
    final rows = await db.select(db.settings).get();
    var settings = _parseSettings({for (final row in rows) row.key: row.value});
    if (file == null) return settings;

    try {
      // An existing library can have no settings if every default was kept.
      if (rows.isEmpty &&
          await file.exists() &&
          await (db.select(db.documents)..limit(1)).getSingleOrNull() == null &&
          await (db.select(db.folders)..limit(1)).getSingleOrNull() == null) {
        final json = jsonDecode(await file.readAsString());
        if (json is Map<String, dynamic>) {
          // Old backups wrote "enhance" even when the user chose no filter.
          // Never apply this migration to an existing database.
          if (!json.containsKey('version') &&
              json[SettingKeys.defaultFilter] == ScanFilter.enhance.name) {
            json.remove(SettingKeys.defaultFilter);
          }
          settings = _parseSettings({
            for (final entry in json.entries)
              if (entry.value is String) entry.key: entry.value as String,
          });
          await db.batch(
            (batch) => batch.insertAll(db.settings, [
              for (final entry in _backupValues(settings).entries)
                SettingsCompanion.insert(key: entry.key, value: entry.value),
            ]),
          );
        }
      }
      // Only the complete, atomically replaced file is eligible for backup.
      final pending = File('${file.path}.tmp');
      await pending.writeAsString(
        jsonEncode({'version': 2, ..._backupValues(settings)}),
        flush: true,
      );
      await pending.rename(file.path);
    } on FormatException {
      // A malformed restore must not prevent startup with local defaults.
    } on FileSystemException {
      // Local SQLite preferences remain usable if backup storage is unavailable.
    }
    return settings;
  }

  return file == null ? read() : db.transaction(read);
}

/// Reads the numeric JPEG quality configured in [db], defaulting to standard.
Future<int> readJpegQualityFromDb(AppDatabase db) async {
  final row = await (db.select(db.settings)
        ..where((t) => t.key.equals(SettingKeys.jpegQuality)))
      .getSingleOrNull();
  return _parseQuality(row?.value).quality;
}

T? _enumByName<T extends Enum>(List<T> values, String? name) {
  if (name == null) return null;
  for (final value in values) {
    if (value.name == name) return value;
  }
  return null;
}

PageJpegQuality _parseQuality(String? raw) {
  if (raw == null) return PageJpegQuality.standard;
  final byName = _enumByName(PageJpegQuality.values, raw);
  if (byName != null) return byName;
  final asInt = int.tryParse(raw);
  if (asInt != null) {
    for (final preset in PageJpegQuality.values) {
      if (preset.quality == asInt) return preset;
    }
  }
  return PageJpegQuality.standard;
}

bool _parseBool(String? raw, {required bool defaultValue}) {
  if (raw == 'true') return true;
  if (raw == 'false') return false;
  return defaultValue;
}

/// Optional preloaded settings supplied at startup before `runApp`.
final initialSettingsProvider = Provider<AppSettings?>((ref) => null);

/// Manages persisted application preferences backed by the `settings` table.
class SettingsNotifier extends Notifier<AppSettings> {
  bool _loaded = false;

  @override
  AppSettings build() {
    final initial = ref.watch(initialSettingsProvider);
    if (initial != null) {
      _loaded = true;
      return initial;
    }
    _loaded = false;
    unawaited(Future.microtask(load));
    return const AppSettings();
  }

  /// Loads persisted settings from SQLite into state.
  Future<void> load() async {
    if (_loaded) return;
    final db = ref.read(appDatabaseProvider);
    final loaded = await readSettingsFromDb(db);
    if (!ref.mounted) return;
    _loaded = true;
    state = loaded;
  }

  Future<void> setLanguage(AppLanguage value) async {
    state = state.copyWith(language: value);
    await _put(SettingKeys.language, value.name);
  }

  Future<void> setThemeMode(ThemeMode value) async {
    state = state.copyWith(themeMode: value);
    await _put(SettingKeys.themeMode, value.name);
  }

  Future<void> setDefaultFilter(ScanFilter value) async {
    state = state.copyWith(defaultFilter: value);
    await _put(SettingKeys.defaultFilter, value.name);
  }

  Future<void> setCaptureResolution(CaptureResolution value) async {
    state = state.copyWith(captureResolution: value);
    await _put(SettingKeys.captureResolution, value.name);
  }

  Future<void> setJpegQuality(PageJpegQuality value) async {
    state = state.copyWith(jpegQuality: value);
    await _put(SettingKeys.jpegQuality, value.name);
  }

  Future<void> setDefaultPdfPageSize(PdfPageSize value) async {
    state = state.copyWith(defaultPdfPageSize: value);
    await _put(SettingKeys.defaultPdfPageSize, value.name);
  }

  Future<void> setAutoRecognizeText(bool value) async {
    state = state.copyWith(autoRecognizeText: value);
    await _put(SettingKeys.autoRecognizeText, value.toString());
  }

  Future<void> setLibraryViewMode(LibraryViewMode value) async {
    state = state.copyWith(libraryViewMode: value);
    await _put(SettingKeys.libraryViewMode, value.name);
  }

  Future<void> _put(String key, String value) async {
    final db = ref.read(appDatabaseProvider);
    await db.into(db.settings).insertOnConflictUpdate(
          SettingsCompanion.insert(key: key, value: value),
        );
    if (Platform.isAndroid) await readSettingsFromDb(db);
  }
}

/// Application settings backed by the `settings` Drift table.
final settingsProvider =
    NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);
