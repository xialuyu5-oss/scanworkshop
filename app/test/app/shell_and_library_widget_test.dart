import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:scanworkshop/app/app.dart';
import 'package:scanworkshop/app/router.dart';
import 'package:scanworkshop/data/database.dart';
import 'package:scanworkshop/data/document_repository.dart';
import 'package:scanworkshop/data/settings.dart';
import 'package:scanworkshop/engine/engine_provider.dart';
import 'package:scanworkshop/engine/fake_scan_engine.dart';
import 'package:scanworkshop/engine/page_draft.dart';
import 'package:scanworkshop/engine/scan_engine.dart';
import 'package:scanworkshop/features/capture/capture_temp_dir.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late Directory tempDir;
  late FakeScanEngine engine;

  setUp(() async {
    db = AppDatabase.inMemory();
    tempDir = await Directory.systemTemp.createTemp('scanworkshop_ui_test_');
    engine = FakeScanEngine();
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<String> writeSampleImage(String name) async {
    final f = File(p.join(tempDir.path, 'samples', name));
    await f.parent.create(recursive: true);
    await f.writeAsBytes(FakeScanEngine.tinyJpeg);
    return f.path;
  }

  Widget buildApp({
    AppSettings initialSettings = const AppSettings(language: AppLanguage.en),
    String initialRoute = '/',
  }) {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        scanEngineProvider.overrideWithValue(engine),
        captureTempDirProvider.overrideWithValue(() async => tempDir),
        supportDirectoryProvider.overrideWithValue(Future.value(tempDir)),
        initialSettingsProvider.overrideWithValue(initialSettings),
        initialRouteProvider.overrideWithValue(initialRoute),
      ],
      child: const ScanWorkshopApp(),
    );
  }

  void setViewport(WidgetTester tester, double width, [double height = 844]) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Future<void> unmountAndFlush(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  }

  testWidgets('empty library shows empty state and local-only pill', (tester) async {
    setViewport(tester, 390);
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.text('No documents yet'), findsOneWidget);
    expect(find.byKey(const Key('library_local_only_pill')), findsOneWidget);
    expect(find.text('Processed on this device only'), findsOneWidget);

    await unmountAndFlush(tester);
  });

  testWidgets('filled library lists documents, toggles grid, searches, and multi-selects', (tester) async {
    setViewport(tester, 390);
    await tester.runAsync(() async {
      final repo = DriftDocumentRepository(
        db: db,
        engine: engine,
        supportDirProvider: () async => tempDir,
      );
      final img = await writeSampleImage('doc1.jpg');
      final id1 = await repo.createDocument(
        title: 'Passport Scan',
        drafts: [PageDraft(sourcePath: img), PageDraft(sourcePath: img)],
      );
      await repo.createDocument(
        title: 'Utility Bill',
        drafts: [PageDraft(sourcePath: img)],
      );
      final doc1 = (await repo.getDocument(id1))!;
      await repo.saveOcr(doc1.pages.first.id, const [
        OcrLine(text: 'Republic of Example', quad: fullQuad, confidence: 0.99),
      ]);
    });

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.text('Passport Scan'), findsOneWidget);
    expect(find.text('Utility Bill'), findsOneWidget);
    expect(find.textContaining('2 pages'), findsOneWidget);

    // Toggle to grid view.
    await tester.tap(find.byKey(const Key('library_view_toggle')));
    await tester.pumpAndSettle();
    expect(find.byType(GridView), findsOneWidget);

    // Search by recognised text.
    await tester.enterText(
      find.byKey(const Key('library_search_field')),
      'Republic',
    );
    await tester.pumpAndSettle();
    expect(find.text('Passport Scan'), findsOneWidget);
    expect(find.text('Utility Bill'), findsNothing);

    // Clear search and test long-press multi-select.
    await tester.enterText(find.byKey(const Key('library_search_field')), '');
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Passport Scan'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);

    await unmountAndFlush(tester);
  });

  testWidgets('shell at 390 px uses bottom bar and top-bar settings icon', (tester) async {
    setViewport(tester, 390);
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('bottom_nav_documents')), findsOneWidget);
    expect(find.byKey(const Key('bottom_nav_scan')), findsOneWidget);
    expect(find.byKey(const Key('library_settings_button')), findsOneWidget);
    expect(find.byKey(const Key('app_sidebar')), findsNothing);

    // Open Scan menu.
    await tester.tap(find.byKey(const Key('bottom_nav_scan')));
    await tester.pumpAndSettle();
    expect(find.text('Import images'), findsWidgets);
    expect(find.text('Import PDF'), findsWidgets);
    Navigator.of(tester.element(find.text('Import PDF').last)).pop();
    await tester.pumpAndSettle();


    // Navigate back to Documents, then Settings.
    await tester.tap(find.byKey(const Key('bottom_nav_documents')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('library_settings_button')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Open-source licences'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Privacy'), findsOneWidget);
    expect(find.text('Storage used'), findsOneWidget);
    expect(find.text('Open-source licences'), findsOneWidget);

    await unmountAndFlush(tester);
  });

  testWidgets('shell at 1280 px uses left sidebar without bottom bar', (tester) async {
    setViewport(tester, 1280, 800);
    await tester.pumpWidget(
      buildApp(
        initialSettings: const AppSettings(
          language: AppLanguage.en,
          themeMode: ThemeMode.dark,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('app_sidebar')), findsOneWidget);
    expect(find.byKey(const Key('sidebar_new_scan')), findsOneWidget);
    expect(find.byKey(const Key('sidebar_all_documents')), findsOneWidget);
    expect(find.byKey(const Key('sidebar_settings')), findsOneWidget);
    expect(find.byKey(const Key('bottom_nav_scan')), findsNothing);
    expect(find.byKey(const Key('library_settings_button')), findsNothing);


    await tester.tap(find.byKey(const Key('sidebar_settings')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Privacy'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Privacy'), findsOneWidget);

    await unmountAndFlush(tester);
  });

  testWidgets('a conflicting page edit keeps the local draft until discarded', (tester) async {
    setViewport(tester, 1280, 800);
    final repo = DriftDocumentRepository(
      db: db,
      engine: engine,
      supportDirProvider: () async => tempDir,
    );
    late int docId;
    late DocPage opened;
    await tester.runAsync(() async {
      docId = await repo.createDocument(drafts: [
        PageDraft(sourcePath: await writeSampleImage('original.jpg')),
      ]);
      opened = (await repo.getDocument(docId))!.pages.single;
    });
    await tester.pumpWidget(buildApp(initialRoute: '/doc/$docId'));
    await tester.pumpAndSettle();

    // The document stays busy under the conflict dialog. Wait for the actual
    // control and allow its route transition and local file operations to run.
    Future<void> waitFor(Finder finder) async {
      final control = finder.hitTestable();
      final clock = tester.binding.clock;
      final deadline = clock.fromNowBy(const Duration(seconds: 30));
      while (control.evaluate().isEmpty && clock.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      expect(control, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 350));
    }

    await tester.tap(find.text('Edit'));
    await waitFor(find.text('Lighten'));
    await tester.tap(find.text('Lighten'));
    await tester.pump();
    await tester.runAsync(() async {
      await repo.updatePage(
        opened.id,
        PageDraft(
          sourcePath: await writeSampleImage('replacement.jpg'),
          rotation: ScanRotation.deg90,
          filter: ScanFilter.enhance,
        ),
      );
      expect(await File(opened.sourcePath).exists(), isFalse);
    });

    const conflict = 'This page changed elsewhere. Your edits were not saved.';
    await tester.tap(find.text('Save'));
    await waitFor(find.text(conflict));
    await tester.tap(find.text('Keep editing'));
    await waitFor(find.text('Lighten'));
    final selectedFilter = find.byWidgetPredicate((widget) =>
        widget is Semantics &&
        widget.properties.label == 'Lighten' &&
        widget.properties.selected == true);
    expect(selectedFilter, findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await waitFor(find.text(conflict));
    await tester.tap(find.text('Keep editing'));
    await waitFor(find.text('Lighten'));
    expect(selectedFilter, findsOneWidget);
    await tester.tap(find.text('Save'));
    await waitFor(find.text(conflict));
    await tester.tap(find.text('Discard'));
    final editButton = find.ancestor(
      of: find.text('Edit'),
      matching: find.byWidgetPredicate((w) => w is OutlinedButton && w.enabled),
    );
    await waitFor(editButton);
    final kept = (await repo.getDocument(docId))!.pages.single;
    expect(kept.imageVersion, opened.imageVersion + 1);
    expect(kept.draft.rotation, ScanRotation.deg90);
    expect(kept.draft.filter, ScanFilter.enhance);

    await tester.tap(editButton);
    await waitFor(find.text('Lighten'));
    await tester.tap(find.text('Lighten'));
    await tester.tap(find.text('Save'));
    await waitFor(editButton);
    final saved = (await repo.getDocument(docId))!.pages.single;
    expect(saved.imageVersion, kept.imageVersion + 1);
    expect(saved.sourcePath, kept.sourcePath);
    expect(saved.draft.rotation, ScanRotation.deg90);
    expect(saved.draft.filter, ScanFilter.lighten);
    final temporarySources = tempDir.listSync(recursive: true).where(
      (entry) => p.basename(entry.path).startsWith('document_edit_'),
    );
    expect(temporarySources, isEmpty);
    await unmountAndFlush(tester);
  });

  testWidgets('document screen adapts between compact grid and three-pane layout', (tester) async {
    late int docId;
    await tester.runAsync(() async {
      final repo = DriftDocumentRepository(
        db: db,
        engine: engine,
        supportDirProvider: () async => tempDir,
      );
      final img = await writeSampleImage('p.jpg');
      docId = await repo.createDocument(
        title: 'Lease Agreement',
        drafts: [PageDraft(sourcePath: img), PageDraft(sourcePath: img)],
      );
    });

    // Expanded desktop width (>= 1024 px): three panes.
    setViewport(tester, 1280, 800);
    await tester.pumpWidget(buildApp(initialRoute: '/doc/$docId'));
    await tester.pumpAndSettle();

    expect(find.text('Lease Agreement'), findsOneWidget);
    expect(find.byKey(const Key('document_page_rail')), findsOneWidget);
    expect(find.byKey(const Key('document_inspector')), findsOneWidget);
    expect(find.text('Recognise text'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);

    // Compact width (< 1024 px): page grid without rail/inspector.
    setViewport(tester, 390, 844);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('document_page_rail')), findsNothing);
    expect(find.byKey(const Key('document_inspector')), findsNothing);
    expect(find.text('Page 1'), findsOneWidget);
    expect(find.text('Page 2'), findsOneWidget);

    await unmountAndFlush(tester);
  });
}
