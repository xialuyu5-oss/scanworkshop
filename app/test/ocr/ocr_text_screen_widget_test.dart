import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:scanworkshop/features/export/export_actions.dart';
import 'package:scanworkshop/features/export/export_service.dart';
import 'package:scanworkshop/features/ocr/ocr_service.dart';
import 'package:scanworkshop/features/ocr/ocr_text_screen.dart';
import 'package:scanworkshop/l10n/app_localizations.dart';
import 'package:scanworkshop/ui/theme.dart';

class FakeOcrAssetBundle extends AssetBundle {
  FakeOcrAssetBundle(this.assets);

  final Map<String, List<int>> assets;

  @override
  Future<ByteData> load(String key) async {
    final bytes = assets[key];
    if (bytes == null) throw StateError('Missing test asset $key');
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}

Map<String, List<int>> modelAssets() => {
  'assets/models/ppocrv5/det/inference.onnx': List.filled(128, 1),
  'assets/models/ppocrv5/rec/inference.onnx': List.filled(256, 2),
  'assets/models/ppocrv5/rec/inference.yml': List.filled(64, 3),
};

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late Directory tempDir;
  late FakeScanEngine engine;
  late DriftDocumentRepository repository;

  setUp(() async {
    db = AppDatabase.inMemory();
    tempDir = await Directory.systemTemp.createTemp('sw_ocr_screen_test_');
    engine = FakeScanEngine(
      lines: const [
        OcrLine(text: 'Automatic text', quad: fullQuad, confidence: 0.9),
      ],
    );
    repository = DriftDocumentRepository(
      db: db,
      engine: engine,
      supportDirProvider: () async => tempDir,
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  void setViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Future<int> createDocument({required int pages}) async {
    final source = File(p.join(tempDir.path, 'ocr-screen-source.jpg'));
    await source.writeAsBytes(FakeScanEngine.tinyJpeg);
    return repository.createDocument(
      title: 'Text fixture',
      drafts: List.generate(pages, (_) => PageDraft(sourcePath: source.path)),
    );
  }

  Widget buildScreen({
    required int documentId,
    int? initialPageId,
    AssetBundle? assetBundle,
  }) {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        scanEngineProvider.overrideWithValue(engine),
        supportDirectoryProvider.overrideWithValue(Future.value(tempDir)),
        initialSettingsProvider.overrideWithValue(
          const AppSettings(language: AppLanguage.en),
        ),
        ocrAssetBundleProvider.overrideWithValue(
          assetBundle ?? FakeOcrAssetBundle(modelAssets()),
        ),
        exportTempDirectoryProvider.overrideWithValue(() async => tempDir),
        exportShareHandlerProvider.overrideWithValue((result) async => true),
        exportSaveHandlerProvider.overrideWithValue((result) async => true),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: OcrTextScreen(
          documentId: documentId,
          initialPageId: initialPageId,
        ),
      ),
    );
  }

  Future<bool> pumpUntil(
    WidgetTester tester,
    bool Function() condition, {
    int attempts = 40,
  }) async {
    await tester.pump();
    for (var i = 0; i < attempts; i++) {
      if (condition()) return true;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 5));
    }
    return condition();
  }

  Future<void> unmountAndFlush(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  }

  testWidgets(
    'text screen shows page chips, selects pages and offers copy/export actions',
    (tester) async {
      setViewport(tester);
      late int documentId;
      late int secondPageId;
      await tester.runAsync(() async {
        documentId = await createDocument(pages: 2);
        final document = await repository.getDocument(documentId);
        secondPageId = document!.pages[1].id;
        await repository.saveOcr(document.pages[0].id, const [
          OcrLine(text: 'First page text', quad: fullQuad, confidence: 0.9),
        ]);
        await repository.saveOcr(document.pages[1].id, const [
          OcrLine(text: 'Second page text', quad: fullQuad, confidence: 0.9),
        ]);
      });

      await tester.pumpWidget(
        buildScreen(documentId: documentId, initialPageId: secondPageId),
      );
      final loaded = await pumpUntil(
        tester,
        () => find.byType(SelectableText).evaluate().isNotEmpty,
      );
      expect(loaded, isTrue);

      expect(find.text('Recognised text'), findsOneWidget);
      expect(find.text('Page 1'), findsOneWidget);
      expect(find.text('Page 2'), findsOneWidget);
      expect(find.byKey(const Key('ocr_copy_page_button')), findsOneWidget);
      expect(find.byKey(const Key('ocr_copy_all_button')), findsOneWidget);
      expect(
        find.byKey(const Key('ocr_recognize_again_button')),
        findsOneWidget,
      );

      var selectable = tester.widget<SelectableText>(
        find.byType(SelectableText),
      );
      expect(selectable.data, 'Second page text');

      await tester.tap(find.text('Page 1'));
      await tester.pump();
      selectable = tester.widget<SelectableText>(find.byType(SelectableText));
      expect(selectable.data, 'First page text');

      await unmountAndFlush(tester);
    },
  );

  testWidgets(
    'screen starts recognition for missing text and shows the stored result',
    (tester) async {
      setViewport(tester);
      late int documentId;
      await tester.runAsync(() async {
        documentId = await createDocument(pages: 1);
      });

      await tester.pumpWidget(buildScreen(documentId: documentId));
      final shown = await pumpUntil(
        tester,
        () => find.byType(SelectableText).evaluate().isNotEmpty,
        attempts: 80,
      );

      expect(shown, isTrue);
      expect(engine.calls.where((call) => call == 'loadOcr'), hasLength(1));
      expect(engine.calls.where((call) => call == 'recognize'), hasLength(1));
      final selectable = tester.widget<SelectableText>(
        find.byType(SelectableText),
      );
      expect(selectable.data, 'Automatic text');

      await unmountAndFlush(tester);
    },
  );

  testWidgets('missing models explain why recognition is unavailable', (
    tester,
  ) async {
    setViewport(tester);
    late int documentId;
    await tester.runAsync(() async {
      documentId = await createDocument(pages: 1);
    });

    await tester.pumpWidget(
      buildScreen(
        documentId: documentId,
        assetBundle: FakeOcrAssetBundle(const {}),
      ),
    );
    final shown = await pumpUntil(
      tester,
      () => find
          .textContaining('This build has no recognition models')
          .evaluate()
          .isNotEmpty,
      attempts: 80,
    );

    expect(shown, isTrue);
    expect(
      find.textContaining('does not include the text recognition models'),
      findsOneWidget,
    );
    expect(
      find.text('No text has been recognised on this page'),
      findsOneWidget,
    );
    expect(engine.calls.where((call) => call == 'loadOcr'), isEmpty);
    expect(engine.calls.where((call) => call == 'recognize'), isEmpty);

    await unmountAndFlush(tester);
  });
}
