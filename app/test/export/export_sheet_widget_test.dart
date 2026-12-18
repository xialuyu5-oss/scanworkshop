import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart' hide ImageInfo;
import 'package:flutter/rendering.dart' show RenderParagraph;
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
import 'package:scanworkshop/features/export/export_entry.dart';
import 'package:scanworkshop/features/export/export_service.dart';
import 'package:scanworkshop/features/export/export_sheet.dart';
import 'package:scanworkshop/l10n/app_localizations.dart';
import 'package:scanworkshop/ui/theme.dart';

class _PausingExportEngine extends FakeScanEngine {
  Future<void> Function(String)? afterFirstImage;

  @override
  Future<ImageInfo> exportPageImage({
    required String inputPath,
    required String outputPath,
    required ExportImageFormat format,
    int? maxLongEdge,
    int jpegQuality = 85,
  }) async {
    final image = await super.exportPageImage(
      inputPath: inputPath,
      outputPath: outputPath,
      format: format,
      maxLongEdge: maxLongEdge,
      jpegQuality: jpegQuality,
    );
    final pause = afterFirstImage;
    afterFirstImage = null;
    await pause?.call(outputPath);
    return image;
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late Directory tempDir;
  late _PausingExportEngine engine;
  late List<ExportResult> savedResults;
  late DriftDocumentRepository repository;
  late List<ExportResult> sharedResults;

  setUp(() async {
    db = AppDatabase.inMemory();
    tempDir = await Directory.systemTemp.createTemp('sw_export_sheet_test_');
    engine = _PausingExportEngine();
    savedResults = [];
    repository = DriftDocumentRepository(
      db: db,
      engine: engine,
      supportDirProvider: () async => tempDir,
    );
    sharedResults = [];
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  void setViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Future<int> createDocument() async {
    final source = File(p.join(tempDir.path, 'sheet-source.jpg'));
    await source.writeAsBytes(FakeScanEngine.tinyJpeg);
    final documentId = await repository.createDocument(
      title: 'Sheet fixture',
      drafts: [
        PageDraft(sourcePath: source.path),
        PageDraft(sourcePath: source.path),
      ],
    );
    final document = await repository.getDocument(documentId);
    for (final page in document!.pages) {
      await repository.saveOcr(page.id, const [
        OcrLine(text: 'Sheet text', quad: fullQuad, confidence: 0.9),
      ]);
    }
    return documentId;
  }

  Widget buildSheet(
    int documentId, {
    bool acceptSave = true,
    ExportSaveHandler? saveHandler,
    bool openRoute = false,
    Locale locale = const Locale('en'),
    Brightness brightness = Brightness.light,
  }) {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        scanEngineProvider.overrideWithValue(engine),
        supportDirectoryProvider.overrideWithValue(Future.value(tempDir)),
        initialSettingsProvider.overrideWithValue(
          const AppSettings(language: AppLanguage.en),
        ),
        exportTempDirectoryProvider.overrideWithValue(() async => tempDir),
        exportShareHandlerProvider.overrideWithValue((result) async {
          sharedResults.add(result);
          return true;
        }),
        exportSaveHandlerProvider.overrideWithValue(
          saveHandler ??
              (result) async {
                savedResults.add(result);
                return acceptSave;
              },
        ),
      ],
      child: MaterialApp(
        locale: locale,
        theme: buildTheme(brightness),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: openRoute
              ? Builder(
                  builder: (context) => TextButton(
                    onPressed: () =>
                        showExportSheet(context, documentId: documentId),
                    child: const Text('Open export'),
                  ),
                )
              : ExportSheet(documentId: documentId),
        ),
      ),
    );
  }

  Future<void> flushUi(WidgetTester tester, {bool Function()? until}) async {
    await tester.pump();
    for (var i = 0; i < (until == null ? 40 : 300); i++) {
      if (until != null && until()) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 5));
    }
  }

  Future<void> unmountAndFlush(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  }

  testWidgets('export sheet shows PDF options and shares a PDF export', (
    tester,
  ) async {
    setViewport(tester);
    late int documentId;
    await tester.runAsync(() async {
      documentId = await createDocument();
    });

    await tester.pumpWidget(buildSheet(documentId));
    await flushUi(tester);

    expect(find.text('Export'), findsOneWidget);
    expect(
      find.text('Include text layer (searchable, copyable)'),
      findsOneWidget,
    );
    expect(find.text('A4'), findsOneWidget);
    expect(find.textContaining('No watermark'), findsOneWidget);

    final textLayer = tester.widget<SwitchListTile>(
      find.byKey(const Key('export_text_layer_switch')),
    );
    expect(textLayer.value, isTrue);

    final nameField = tester.widget<TextField>(
      find.byKey(const Key('export_file_name_field')),
    );
    expect(nameField.controller!.text, 'Sheet fixture');

    engine.calls.clear();
    await tester.tap(find.byKey(const Key('export_share_button')));
    await flushUi(tester);

    expect(engine.calls.where((call) => call == 'exportPdf'), hasLength(1));
    expect(sharedResults, hasLength(1));
    expect(sharedResults.single.format, ExportFormat.pdf);
    expect(sharedResults.single.pageCount, 2);
    expect(sharedResults.single.files.single.mimeType, 'application/pdf');
    expect(File(sharedResults.single.files.single.path).existsSync(), isTrue);
    expect(find.byKey(const Key('export_result_summary')), findsOneWidget);
    expect(find.textContaining('Saved'), findsNothing);
    expect(find.textContaining('2 pages'), findsWidgets);

    await unmountAndFlush(tester);
  });

  testWidgets(
    'mobile PDF save is separate from sharing; cancelled picker is not success',
    (tester) async {
      setViewport(tester);
      late int id;
      await tester.runAsync(() async {
        id = await createDocument();
      });
      await tester.pumpWidget(buildSheet(id, acceptSave: false));
      await flushUi(tester);
      final save = find.byKey(const Key('export_save_button'));
      expect(save.hitTestable(), findsOneWidget);
      await tester.tap(save);
      await flushUi(
        tester,
        until: () =>
            savedResults.isNotEmpty &&
            !File(savedResults.single.files.single.path).parent.existsSync(),
      );
      expect(savedResults.single.format, ExportFormat.pdf);
      expect(
        File(savedResults.single.files.single.path).parent.existsSync(),
        isFalse,
      );
      expect(sharedResults, isEmpty);
      expect(find.byKey(const Key('export_result_summary')), findsNothing);
      await unmountAndFlush(tester);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'save shows the final Android picker name, not the suggested name',
    (t) async {
      final id = (await t.runAsync(createDocument))!;
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 792);
      addTearDown(t.view.reset);
      const channel = MethodChannel('scanworkshop/files');
      final messages =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messages.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'pickDestination') return 'content://documents/42';
        expect(call.method, 'writeDestination');
        return 'Book (1).pdf';
      });
      addTearDown(() => messages.setMockMethodCallHandler(channel, null));
      await t.pumpWidget(
        buildSheet(id, openRoute: true, saveHandler: saveExportResult),
      );
      await t.tap(find.text('Open export'));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const Key('export_file_name_field')),
        'Book',
      );
      final button = find.byKey(const Key('export_save_button'));
      await t.tap(button);
      final summary = find.byKey(const Key('export_result_summary'));
      await flushUi(t, until: () => summary.evaluate().isNotEmpty);
      expect(find.textContaining('Book (1).pdf').hitTestable(), findsOneWidget);
      expect(find.textContaining('content://'), findsNothing);
      expect(
        t.getRect(summary).bottom,
        lessThanOrEqualTo(t.getRect(button).top),
      );
      await unmountAndFlush(t);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  for (final fail in [false, true]) {
    testWidgets('save releases only the temporary copy (failure: $fail)', (
      tester,
    ) async {
      setViewport(tester);
      final id = (await tester.runAsync(createDocument))!;
      final destination = File(p.join(tempDir.path, 'chosen.pdf'));
      File? copy;
      await tester.pumpWidget(
        buildSheet(
          id,
          saveHandler: (result) async {
            copy = File(result.files.single.path);
            if (fail) throw FileSystemException('write failed');
            await copy!.copy(destination.path);
            return true;
          },
        ),
      );
      await flushUi(tester);
      final save = find.byKey(const Key('export_save_button'));
      expect(save.hitTestable(), findsOneWidget);
      await tester.tap(save);
      final finished = find.byKey(
        Key(fail ? 'export_error_text' : 'export_result_summary'),
      );
      await flushUi(tester, until: () => finished.evaluate().isNotEmpty);
      expect(finished, findsOneWidget);
      expect(copy!.parent.existsSync(), isFalse);
      expect(destination.existsSync(), !fail);
      await unmountAndFlush(tester);
    });
  }

  testWidgets('JPG format shares one image per page', (tester) async {
    setViewport(tester);
    late int documentId;
    await tester.runAsync(() async {
      documentId = await createDocument();
    });

    await tester.pumpWidget(buildSheet(documentId));
    await flushUi(tester);
    await tester.tap(find.text('JPG'));
    await tester.pump();
    expect(find.text('Save each page as a JPG image'), findsOneWidget);
    expect(find.byKey(const Key('export_save_button')), findsNothing);
    expect(find.byKey(const Key('export_text_layer_switch')), findsNothing);
    expect(
      find.byKey(const Key('export_compression_selector')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('export_share_button')));
    await flushUi(tester, until: () => sharedResults.isNotEmpty);

    expect(sharedResults, hasLength(1));
    expect(sharedResults.single.format, ExportFormat.jpg);
    expect(sharedResults.single.files, hasLength(2));
    expect(sharedResults.single.files[0].fileName, 'Sheet fixture_001.jpg');
    expect(sharedResults.single.files[1].fileName, 'Sheet fixture_002.jpg');
    expect(
      sharedResults.single.files.every((file) => file.mimeType == 'image/jpeg'),
      isTrue,
    );
    expect(engine.calls.where((call) => call == 'exportPdf'), isEmpty);

    await unmountAndFlush(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets(
    'PNG format shares lossless PNG per page and honours compression preset',
    (tester) async {
      setViewport(tester);
      late int documentId;
      await tester.runAsync(() async {
        documentId = await createDocument();
      });

      await tester.pumpWidget(buildSheet(documentId));
      await flushUi(tester);
      await tester.tap(find.text('PNG'));
      await tester.pump();
      expect(
        find.text('Save each page as a lossless PNG image'),
        findsOneWidget,
      );
      expect(find.text('Original pixels · lossless PNG'), findsOneWidget);

      await tester.tap(find.text('Balanced'));
      await tester.pump();
      expect(find.text('Up to 2000 px · lossless PNG'), findsOneWidget);

      await tester.tap(find.byKey(const Key('export_share_button')));
      await flushUi(tester, until: () => sharedResults.isNotEmpty);

      expect(sharedResults, hasLength(1));
      expect(sharedResults.single.format, ExportFormat.png);
      expect(sharedResults.single.files, hasLength(2));
      expect(sharedResults.single.files[0].fileName, 'Sheet fixture_001.png');
      expect(sharedResults.single.files[1].fileName, 'Sheet fixture_002.png');
      expect(
        sharedResults.single.files.every(
          (file) => file.mimeType == 'image/png',
        ),
        isTrue,
      );
      expect(
        engine.calls.where((call) => call == 'exportPageImage'),
        hasLength(2),
      );

      await unmountAndFlush(tester);
    },
  );

  for (final button in ['share', 'save']) {
    testWidgets('a crop after the first JPG prevents $button delivery', (
      tester,
    ) async {
      setViewport(tester);
      late DocumentDetail document;
      final red = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC',
      );
      final blue = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgYPgPAAEDAQAIicLsAAAAAElFTkSuQmCC',
      );
      await tester.runAsync(() async {
        final id = await createDocument();
        document = (await repository.getDocument(id))!;
        // The fake JPG encoder copies its input, preserving each colour marker.
        await File(document.pages.first.pagePath).writeAsBytes(red);
        await File(document.pages.last.pagePath).writeAsBytes(blue);
      });
      final written = Completer<String>();
      final resume = Completer<void>();
      engine.afterFirstImage = (path) async {
        written.complete(path);
        await resume.future;
      };

      await tester.pumpWidget(buildSheet(document.id));
      await flushUi(tester);
      await tester.tap(find.text('JPG'));
      await tester.pump();
      await tester.tap(find.text('Compact'));
      await tester.pump();
      await tester.tap(find.byKey(Key('export_${button}_button')));
      await flushUi(tester, until: () => written.isCompleted);
      expect(written.isCompleted, isTrue);
      final image = File(await written.future);
      await tester.runAsync(() async {
        expect(await image.readAsBytes(), red);
        final first = document.pages.first;
        await repository.updatePage(
          first.id,
          first.draft.copyWith(
            quad: const ScanQuad(
              tl: ScanPoint(x: 0, y: 0),
              tr: ScanPoint(x: .5, y: 0),
              bl: ScanPoint(x: 0, y: 1),
              br: ScanPoint(x: .5, y: 1),
            ),
          ),
        );
        final edited = (await repository.getDocument(document.id))!.pages.first;
        expect(edited.imageVersion, first.imageVersion + 1);
      });
      resume.complete();
      final error = find.byKey(const Key('export_error_text'));
      await flushUi(tester, until: () => error.evaluate().isNotEmpty);
      expect(error, findsOneWidget);
      expect(sharedResults, isEmpty);
      expect(savedResults, isEmpty);
      expect(image.parent.existsSync(), isFalse);
      await unmountAndFlush(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }

  for (final (size, locale, theme, scale, keyboard) in const [
    (Size(360, 792), Locale('zh'), Brightness.dark, 1.0, 304.0),
    (Size(360, 640), Locale('en'), Brightness.light, 1.6, 284.0),
    (Size(360, 740), Locale('en'), Brightness.dark, 2.0, 304.0),
    (Size(740, 360), Locale('ja'), Brightness.dark, 1.6, 176.0),
    (Size(1440, 900), Locale('zh'), Brightness.light, 1.6, 320.0),
  ]) {
    testWidgets(
      'save is visible on opening and above the keyboard: $size $locale',
      (t) async {
        final id = (await t.runAsync(createDocument))!;
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        final side = size.height == 360 ? 56.0 : 0.0;
        final bottom = size.height == 792 ? 44.0 : 24.0;
        t.view.viewPadding = t.view.padding = FakeViewPadding(
          left: side,
          top: 24,
          right: side,
          bottom: bottom,
        );
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await t.pumpWidget(
          buildSheet(id, openRoute: true, locale: locale, brightness: theme),
        );
        await t.tap(find.text('Open export'));
        await t.pumpAndSettle();
        final save = find.byKey(const Key('export_save_button'));
        final share = find.byKey(const Key('export_share_button'));
        final field = find.byKey(const Key('export_file_name_field'));
        final l10n = AppLocalizations.of(t.element(find.byType(ExportSheet)));
        final label = l10n.exportSaveToFile;
        void checkActions(double inset) {
          expect(t.takeException(), isNull);
          for (final action in [save, share]) {
            final rect = t.getRect(action);
            expect(rect.bottom, lessThanOrEqualTo(size.height - inset));
            expect(rect.top, greaterThanOrEqualTo(24));
            expect(rect.left, greaterThanOrEqualTo(side));
            expect(rect.right, lessThanOrEqualTo(size.width - side));
            expect(rect.shortestSide, greaterThanOrEqualTo(44));
            expect(action.hitTestable(), findsOneWidget);
          }
          expect(find.text(label).hitTestable(), findsOneWidget);
        }

        checkActions(bottom);
        if (scale == 2) {
          for (final text in ['Original', 'Balanced', 'Compact']) {
            final label = t.renderObject<RenderParagraph>(find.text(text));
            final boxes = label.getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: text.length),
            );
            expect(label.didExceedMaxLines, isFalse);
            expect(boxes.map((b) => b.top).toSet(), hasLength(1), reason: text);
          }
        }
        final initial = t.getRect(save);
        expect(field.hitTestable(), findsOneWidget);
        expect(t.getRect(field).bottom, lessThanOrEqualTo(initial.top));
        expect(find.byKey(const Key('export_result_summary')), findsNothing);
        await t.tap(field);
        await t.enterText(field, 'Book');
        t.view.viewInsets = FakeViewPadding(bottom: keyboard);
        t.view.padding = FakeViewPadding(left: side, top: 24, right: side);
        await t.pumpAndSettle();
        checkActions(keyboard);
        expect(field.hitTestable(), findsOneWidget);
        expect(t.getRect(field).bottom, lessThanOrEqualTo(t.getRect(save).top));
        await t.tap(save);
        t.view.resetViewInsets();
        t.view.padding = FakeViewPadding(
          left: side,
          top: 24,
          right: side,
          bottom: bottom,
        );
        final result = find.byKey(const Key('export_result_summary'));
        await flushUi(t, until: () => result.evaluate().isNotEmpty);
        await t.pumpAndSettle();
        expect(savedResults.single.files.single.fileName, 'Book.pdf');
        expect(sharedResults, isEmpty);
        checkActions(bottom);
        expect(result.hitTestable(), findsOneWidget);
        expect(t.getRect(result).top, greaterThanOrEqualTo(24));
        expect(
          t.getRect(result).bottom,
          lessThanOrEqualTo(t.getRect(save).top),
        );
        expect(find.textContaining(l10n.exportSaved), findsOneWidget);
        await t.enterText(field, 'Renamed');
        await t.pump();
        expect(result, findsNothing);
        await unmountAndFlush(t);
      },
      variant: TargetPlatformVariant.only(
        size.width < 1000 ? TargetPlatform.android : TargetPlatform.windows,
      ),
    );
  }

  testWidgets('export sheet lays out cleanly at 360 px and 1440 px widths', (
    tester,
  ) async {
    late int documentId;
    await tester.runAsync(() async {
      documentId = await createDocument();
    });

    for (final size in [const Size(360, 800), const Size(1440, 900)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(buildSheet(documentId));
      await flushUi(tester);
      expect(tester.takeException(), isNull);
      await unmountAndFlush(tester);
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('empty file name is rejected before exporting', (tester) async {
    setViewport(tester);
    late int documentId;
    await tester.runAsync(() async {
      documentId = await createDocument();
    });

    await tester.pumpWidget(buildSheet(documentId));
    await flushUi(tester);
    await tester.enterText(find.byKey(const Key('export_file_name_field')), '');
    await tester.tap(find.byKey(const Key('export_share_button')));
    await tester.pump();

    expect(find.text('Enter a file name'), findsOneWidget);
    expect(engine.calls.where((call) => call == 'exportPdf'), isEmpty);
    expect(sharedResults, isEmpty);

    await unmountAndFlush(tester);
  });
}
