import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart' hide ImageInfo;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:scanworkshop/data/database.dart';
import 'package:scanworkshop/data/document_repository.dart';
import 'package:scanworkshop/data/settings.dart';
import 'package:scanworkshop/engine/engine_provider.dart';
import 'package:scanworkshop/engine/fake_scan_engine.dart';
import 'package:scanworkshop/engine/page_draft.dart';
import 'package:scanworkshop/engine/scan_engine.dart';
import 'package:scanworkshop/features/settings/settings_screen.dart';
import 'package:scanworkshop/l10n/app_localizations.dart';
import 'package:scanworkshop/ui/theme.dart';

class _QualityCaptureEngine extends FakeScanEngine {
  int? recordedQuality;

  @override
  Future<ImageInfo> renderPage({
    required String inputPath,
    required PageRecipe recipe,
    required String outputPath,
    int jpegQuality = 88,
    String? thumbnailPath,
    int thumbnailLongEdge = 400,
  }) {
    recordedQuality = jpegQuality;
    return super.renderPage(
      inputPath: inputPath,
      recipe: recipe,
      outputPath: outputPath,
      jpegQuality: jpegQuality,
      thumbnailPath: thumbnailPath,
      thumbnailLongEdge: thumbnailLongEdge,
    );
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('settings default values and persistence across containers', () async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);

    final container1 = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container1.dispose);

    final notifier1 = container1.read(settingsProvider.notifier);
    await notifier1.load();

    final defaults = container1.read(settingsProvider);
    expect(defaults.language, AppLanguage.system);
    expect(defaults.themeMode, ThemeMode.system);
    expect(defaults.defaultFilter, ScanFilter.original);
    expect(defaults.captureResolution, CaptureResolution.standard);
    expect(defaults.jpegQuality, PageJpegQuality.standard);
    expect(defaults.defaultPdfPageSize, PdfPageSize.a4);
    expect(defaults.autoRecognizeText, isTrue);
    expect(defaults.libraryViewMode, LibraryViewMode.list);

    await notifier1.setLanguage(AppLanguage.ja);
    await notifier1.setThemeMode(ThemeMode.dark);
    await notifier1.setDefaultFilter(ScanFilter.blackWhite);
    await notifier1.setCaptureResolution(CaptureResolution.high);
    await notifier1.setJpegQuality(PageJpegQuality.high);
    await notifier1.setDefaultPdfPageSize(PdfPageSize.letter);
    await notifier1.setAutoRecognizeText(false);
    await notifier1.setLibraryViewMode(LibraryViewMode.grid);

    // A fresh ProviderContainer reading from the same database sees every setting.
    final container2 = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container2.dispose);

    await container2.read(settingsProvider.notifier).load();
    final reloaded = container2.read(settingsProvider);
    expect(reloaded.language, AppLanguage.ja);
    expect(reloaded.themeMode, ThemeMode.dark);
    expect(reloaded.defaultFilter, ScanFilter.blackWhite);
    expect(reloaded.captureResolution, CaptureResolution.high);
    expect(reloaded.jpegQuality, PageJpegQuality.high);
    expect(reloaded.defaultPdfPageSize, PdfPageSize.letter);
    expect(reloaded.autoRecognizeText, isFalse);
    expect(reloaded.libraryViewMode, LibraryViewMode.grid);
    expect(await readJpegQualityFromDb(db), 92);
  });

  group('SettingsScreen widget', () {
    late AppDatabase db;
    late Directory tempDir;

    setUp(() async {
      db = AppDatabase.inMemory();
      tempDir = await Directory.systemTemp.createTemp('sw_settings_ui_');
    });

    tearDown(() async {
      await db.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    testWidgets(
      'settings screen shows pixel and quality details for resolution and quality',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              scanEngineProvider.overrideWithValue(FakeScanEngine()),
              supportDirectoryProvider.overrideWithValue(Future.value(tempDir)),
              initialSettingsProvider.overrideWithValue(
                const AppSettings(language: AppLanguage.en),
              ),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              theme: buildTheme(Brightness.light),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const SettingsScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('1920×1080'), findsOneWidget);
        expect(find.textContaining('JPEG 85'), findsOneWidget);
        expect(find.textContaining('3000 px'), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('settings_capture_resolution_tile')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('1280×720'), findsOneWidget);
        expect(find.textContaining('3840×2160'), findsOneWidget);

        await tester.tap(find.textContaining('3840×2160'));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('3840×2160'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 10));
      },
    );
  });

  test('repository uses configured JPEG quality when rendering pages', () async {
    final db = AppDatabase.inMemory();
    final tempDir = await Directory.systemTemp.createTemp('scanworkshop_q_');
    final engine = _QualityCaptureEngine();
    addTearDown(() async {
      await db.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        scanEngineProvider.overrideWithValue(engine),
        supportDirectoryProvider.overrideWithValue(Future.value(tempDir)),
      ],
    );
    addTearDown(container.dispose);

    await container
        .read(settingsProvider.notifier)
        .setJpegQuality(PageJpegQuality.small);

    final src = File(p.join(tempDir.path, 'in.jpg'));
    await src.writeAsBytes(FakeScanEngine.tinyJpeg);

    await container.read(documentRepositoryProvider).createDocument(
      title: 'Small',
      drafts: [PageDraft(sourcePath: src.path)],
    );

    expect(engine.recordedQuality, 70);
  });

  test('legacy backups do not turn the old default into a choice', () async {
    final directory = await Directory.systemTemp.createTemp('sw_prefs_');
    addTearDown(() => directory.delete(recursive: true));
    final backup = File(p.join(directory.path, androidPreferencesFileName));
    for (final (value, expected) in [
      ('enhance', ScanFilter.original),
      ('grayscale', ScanFilter.grayscale),
    ]) {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);
      await backup.writeAsString(jsonEncode({'defaultFilter': value}));
      final settings = await readSettingsFromDb(db, backupFile: backup);
      expect(settings.defaultFilter, expected);
      expect((await readSettingsFromDb(db)).defaultFilter, expected);
    }
  });

  test('an empty settings table alone does not mean a new library', () async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    final now = DateTime.utc(2026);
    final page = DocumentsCompanion.insert(
      title: 'Page',
      createdAt: now,
      updatedAt: now,
    );
    await db.into(db.documents).insert(page);
    final directory = await Directory.systemTemp.createTemp('sw_prefs_');
    addTearDown(() => directory.delete(recursive: true));
    final backup = File(p.join(directory.path, androidPreferencesFileName));
    await backup.writeAsString('{"language":"ja","defaultFilter":"enhance"}');
    final current = await readSettingsFromDb(db, backupFile: backup);
    expect(current.language, AppLanguage.system);
    expect(await db.select(db.settings).get(), isEmpty);
    expect((await db.select(db.documents).getSingle()).title, 'Page');
  });

  test('a new draft without a filter keeps the original colours', () {
    const draft = PageDraft(sourcePath: 'new.jpg');
    expect(draft.toRecipe().filter, ScanFilter.original);
  });

  test('Android backs up typed preferences and restores them into an empty library', () async {
    final original = AppDatabase.inMemory();
    final restored = AppDatabase.inMemory();
    final directory = await Directory.systemTemp.createTemp('sw_prefs_');
    addTearDown(() async {
      await original.close();
      await restored.close();
      await directory.delete(recursive: true);
    });
    final backup = File(p.join(directory.path, androidPreferencesFileName));
    for (final entry in {
      SettingKeys.language: 'ja',
      SettingKeys.defaultFilter: 'enhance',
      SettingKeys.jpegQuality: '92',
      SettingKeys.themeMode: 'PRIVATE TITLE',
      'recentDocument': 'PRIVATE FILE PATH',
    }.entries) {
      await original
          .into(original.settings)
          .insert(SettingsCompanion.insert(key: entry.key, value: entry.value));
    }
    final settings = await readSettingsFromDb(original, backupFile: backup);
    final backupText = await backup.readAsString();
    expect(jsonDecode(backupText), {
      'version': 2,
      'language': 'ja',
      'themeMode': 'system',
      'defaultFilter': 'enhance',
      'jpegQuality': 'high',
      'defaultPdfPageSize': 'a4',
      'autoRecognizeText': 'true',
      'libraryViewMode': 'list',
    });

    expect(await readSettingsFromDb(restored, backupFile: backup), settings);
    expect(await readSettingsFromDb(restored), settings);
    expect(await restored.select(restored.documents).get(), isEmpty);
    expect(await restored.select(restored.pages).get(), isEmpty);
  });
}
