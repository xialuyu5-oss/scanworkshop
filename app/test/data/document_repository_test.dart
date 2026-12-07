import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:scanworkshop/data/database.dart';
import 'package:scanworkshop/data/document_repository.dart';
import 'package:scanworkshop/data/import_service.dart';
import 'package:scanworkshop/data/settings.dart';
import 'package:scanworkshop/engine/fake_scan_engine.dart';
import 'package:scanworkshop/engine/page_draft.dart';
import 'package:scanworkshop/engine/scan_engine.dart';

class _RecordingEngine extends FakeScanEngine {
  Future<void> Function()? beforeNextRender;
  int? failOnRenderCall;
  int renderCount = 0;
  int? lastJpegQuality;
  int? lastMaxLongEdge;
  int? lastThumbnailLongEdge;

  @override
  Future<ImageInfo> renderPage({
    required String inputPath,
    required PageRecipe recipe,
    required String outputPath,
    int jpegQuality = 88,
    String? thumbnailPath,
    int thumbnailLongEdge = 400,
  }) async {
    renderCount += 1;
    lastJpegQuality = jpegQuality;
    lastMaxLongEdge = recipe.maxLongEdge;
    lastThumbnailLongEdge = thumbnailLongEdge;
    final beforeRender = beforeNextRender;
    beforeNextRender = null;
    if (beforeRender != null) await beforeRender();
    if (failOnRenderCall != null && renderCount == failOnRenderCall) {
      throw const FileSystemException('Simulated render failure');
    }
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

class _FailingImportEngine extends FakeScanEngine {
  _FailingImportEngine(this.badFileName);

  final String badFileName;

  @override
  Future<ImageInfo> importImage({
    required String inputPath,
    required String outputPath,
    int? maxLongEdge,
    int jpegQuality = 92,
  }) async {
    if (p.basename(inputPath) == badFileName) {
      throw const FormatException('Corrupt image');
    }
    return super.importImage(
      inputPath: inputPath,
      outputPath: outputPath,
      maxLongEdge: maxLongEdge,
      jpegQuality: jpegQuality,
    );
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late Directory tempDir;
  late _RecordingEngine engine;
  late DriftDocumentRepository repo;

  Future<String> writeSourceJpeg(String name) async {
    final file = File(p.join(tempDir.path, 'sources', name));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(FakeScanEngine.tinyJpeg);
    return file.path;
  }

  setUp(() async {
    db = AppDatabase.inMemory();
    tempDir = await Directory.systemTemp.createTemp('scanworkshop_repo_test_');
    engine = _RecordingEngine();
    repo = DriftDocumentRepository(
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

  test('createDocument renders pages, stores files, and uses default dated title', () async {
    final src1 = await writeSourceJpeg('p1.jpg');
    final src2 = await writeSourceJpeg('p2.jpg');

    final docId = await repo.createDocument(
      drafts: [
        PageDraft(sourcePath: src1, filter: ScanFilter.enhance),
        PageDraft(sourcePath: src2, filter: ScanFilter.grayscale),
      ],
    );

    final doc = await repo.getDocument(docId);
    expect(doc, isNotNull);
    expect(doc!.title, isNotEmpty);
    expect(doc.pages, hasLength(2));
    expect(doc.pages[0].position, 0);
    expect(doc.pages[1].position, 1);
    expect(doc.pages[0].draft.filter, ScanFilter.enhance);
    expect(doc.pages[1].draft.filter, ScanFilter.grayscale);

    expect(engine.lastJpegQuality, PageJpegQuality.standard.quality);
    expect(engine.lastMaxLongEdge, maxPageLongEdge);
    expect(engine.lastThumbnailLongEdge, pageThumbnailLongEdge);

    for (final page in doc.pages) {
      expect(await File(page.sourcePath).exists(), isTrue);
      expect(await File(page.pagePath).exists(), isTrue);
      expect(await File(page.thumbPath).exists(), isTrue);
      expect(page.pagePath, contains('doc_$docId'));
    }

    final summaries = await repo.watchDocuments().first;
    expect(summaries, hasLength(1));
    expect(summaries.first.pageCount, 2);
    expect(summaries.first.coverThumbPath, doc.pages.first.thumbPath);
    expect(summaries.first.sizeBytes, greaterThan(0));
    expect(await repo.storageBytes(), greaterThan(0));
  });

  test('addPages appends pages and preserves order', () async {
    final src1 = await writeSourceJpeg('a1.jpg');
    final src2 = await writeSourceJpeg('a2.jpg');
    final src3 = await writeSourceJpeg('a3.jpg');

    final docId = await repo.createDocument(
      title: 'Receipt',
      drafts: [PageDraft(sourcePath: src1)],
    );

    await repo.addPages(docId, [
      PageDraft(sourcePath: src2),
      PageDraft(sourcePath: src3),
    ]);

    final doc = await repo.getDocument(docId);
    expect(doc!.pages.map((p) => p.position).toList(), [0, 1, 2]);
  });

  test('updatePage re-renders page, removes old output, and clears OCR', () async {
    final src = await writeSourceJpeg('edit.jpg');
    final docId = await repo.createDocument(
      title: 'Contract',
      drafts: [PageDraft(sourcePath: src)],
    );

    final before = (await repo.getDocument(docId))!.pages.single;
    await repo.saveOcr(before.id, const [
      OcrLine(text: 'Hello world', quad: fullQuad, confidence: 0.98),
    ]);

    final withOcr = (await repo.getDocument(docId))!.pages.single;
    expect(withOcr.ocrText, 'Hello world');
    expect(withOcr.ocrLines, hasLength(1));

    const newQuad = ScanQuad(
      tl: ScanPoint(x: 0.1, y: 0.1),
      tr: ScanPoint(x: 0.9, y: 0.1),
      br: ScanPoint(x: 0.9, y: 0.9),
      bl: ScanPoint(x: 0.1, y: 0.9),
    );
    await repo.updatePage(
      before.id,
      before.draft.copyWith(
        quad: newQuad,
        rotation: ScanRotation.deg90,
        filter: ScanFilter.blackWhite,
        brightness: 0.2,
        contrast: 0.3,
      ),
    );

    final after = (await repo.getDocument(docId))!.pages.single;
    expect(after.draft.quad, newQuad);
    expect(after.draft.rotation, ScanRotation.deg90);
    expect(after.draft.filter, ScanFilter.blackWhite);
    expect(after.draft.brightness, closeTo(0.2, 1e-6));
    expect(after.draft.contrast, closeTo(0.3, 1e-6));
    expect(after.ocrText, isNull);
    expect(after.ocrLines, isNull);
    expect(await File(after.pagePath).exists(), isTrue);
    expect(await File(after.thumbPath).exists(), isTrue);
    expect(await File(before.pagePath).exists(), isFalse);
    expect(await File(before.thumbPath).exists(), isFalse);
  });

  test('a draft saves against the version it was opened from', () async {
    final id = await repo.createDocument(drafts: [
      PageDraft(sourcePath: await writeSourceJpeg('original.jpg')),
    ]);
    final opened = (await repo.getDocument(id))!.pages.single;
    await repo.updatePage(opened.id, opened.draft.copyWith(brightness: 0.3));
    final current = (await repo.getDocument(id))!.pages.single;

    await repo.updatePageForVersion(
      current.id,
      current.imageVersion,
      current.draft.copyWith(filter: ScanFilter.lighten),
    );

    final saved = (await repo.getDocument(id))!.pages.single;
    expect(saved.imageVersion, current.imageVersion + 1);
    expect(saved.draft.filter, ScanFilter.lighten);
    expect(saved.draft.brightness, 0.3);
    expect(await File(saved.pagePath).exists(), isTrue);
    expect(await File(saved.thumbPath).exists(), isTrue);
  });

  test('a stale draft cannot replace a newer image, recipe or OCR', () async {
    final id = await repo.createDocument(drafts: [
      PageDraft(sourcePath: await writeSourceJpeg('original.jpg')),
    ]);
    final opened = (await repo.getDocument(id))!.pages.single;
    final staleDraft = opened.draft.copyWith(filter: ScanFilter.lighten);
    await repo.updatePage(
      opened.id,
      PageDraft(
        sourcePath: await writeSourceJpeg('replacement.jpg'),
        paper: CropPaper.a4Portrait,
      ),
    );
    final replacement = (await repo.getDocument(id))!.pages.single;
    expect(replacement.imageVersion, opened.imageVersion + 1);
    expect(await File(opened.sourcePath).exists(), isFalse);
    await repo.saveOcrForVersion(replacement.id, replacement.imageVersion, const [
      OcrLine(text: 'Replacement', quad: fullQuad, confidence: 1),
    ]);
    final renders = engine.renderCount;

    await expectLater(
      repo.updatePageForVersion(opened.id, opened.imageVersion, staleDraft),
      throwsA(isA<PageVersionConflict>()),
    );

    final kept = (await repo.getDocument(id))!.pages.single;
    expect(engine.renderCount, renders);
    expect(kept.imageVersion, replacement.imageVersion);
    expect(kept.draft.paper, CropPaper.a4Portrait);
    expect(kept.draft.filter, replacement.draft.filter);
    expect(kept.ocrText, 'Replacement');
    expect(kept.sourcePath, replacement.sourcePath);
    expect(kept.pagePath, replacement.pagePath);
    expect(kept.thumbPath, replacement.thumbPath);
    for (final path in [kept.sourcePath, kept.pagePath, kept.thumbPath]) {
      expect(await File(path).exists(), isTrue);
    }
  });

  test('a competing edit during rendering wins the transaction', () async {
    final id = await repo.createDocument(drafts: [
      PageDraft(sourcePath: await writeSourceJpeg('race.jpg')),
    ]);
    final opened = (await repo.getDocument(id))!.pages.single;
    engine.beforeNextRender = () => repo.updatePage(
      opened.id,
      opened.draft.copyWith(rotation: ScanRotation.deg90),
    );

    await expectLater(
      repo.updatePageForVersion(
        opened.id,
        opened.imageVersion,
        opened.draft.copyWith(filter: ScanFilter.lighten),
      ),
      throwsA(isA<PageVersionConflict>()),
    );

    final winner = (await repo.getDocument(id))!.pages.single;
    expect(winner.imageVersion, opened.imageVersion + 1);
    expect(winner.draft.rotation, ScanRotation.deg90);
    expect(winner.draft.filter, opened.draft.filter);
    final files = await File(winner.pagePath).parent.list().map((f) => f.path).toList();
    expect(files, unorderedEquals([
      winner.sourcePath,
      winner.pagePath,
      winner.thumbPath,
    ]));
  });

  test('reorderPages and deletePages update positions and clean up files', () async {
    final src1 = await writeSourceJpeg('r1.jpg');
    final src2 = await writeSourceJpeg('r2.jpg');
    final src3 = await writeSourceJpeg('r3.jpg');

    final docId = await repo.createDocument(
      title: 'Notes',
      drafts: [
        PageDraft(sourcePath: src1),
        PageDraft(sourcePath: src2),
        PageDraft(sourcePath: src3),
      ],
    );

    final initial = (await repo.getDocument(docId))!.pages;
    await repo.reorderPages(docId, [initial[2].id, initial[0].id, initial[1].id]);

    final reordered = (await repo.getDocument(docId))!.pages;
    expect(reordered.map((p) => p.id).toList(), [
      initial[2].id,
      initial[0].id,
      initial[1].id,
    ]);
    expect(reordered.map((p) => p.position).toList(), [0, 1, 2]);

    final toDelete = reordered[1];
    await repo.deletePages([toDelete.id]);

    final afterDelete = (await repo.getDocument(docId))!.pages;
    expect(afterDelete.map((p) => p.id).toList(), [
      initial[2].id,
      initial[1].id,
    ]);
    expect(afterDelete.map((p) => p.position).toList(), [0, 1]);
    expect(await File(toDelete.pagePath).exists(), isFalse);
    expect(await File(toDelete.thumbPath).exists(), isFalse);
    expect(await File(toDelete.sourcePath).exists(), isFalse);
  });

  test('reorderPages rejects partial, duplicate, foreign and stale orders atomically', () async {
    final draft = PageDraft(sourcePath: await writeSourceJpeg('order.jpg'));
    final id = await repo.createDocument(drafts: [draft, draft]);
    final original = (await repo.getDocument(id))!.pages
        .map((p) => p.id)
        .toList();
    final otherId = await repo.createDocument(drafts: [draft]);
    final foreignPage = (await repo.getDocument(otherId))!.pages.single.id;
    await repo.addPages(id, [draft]);
    final current = (await repo.getDocument(id))!.pages
        .map((p) => p.id)
        .toList();
    for (final invalid in [
      <int>[],
      original,
      [current.last, current.first, current.first],
      [current.last, current.first, foreignPage],
      [...current, current.last],
    ]) {
      await expectLater(repo.reorderPages(id, invalid), throwsStateError);
      final pages = (await repo.getDocument(id))!.pages;
      expect(pages.map((p) => p.id), current);
      expect(pages.map((p) => p.position), [0, 1, 2]);
    }
  });

  test(
    'v1 migration preserves documents and invalidates unversioned OCR',
    () async {
      final file = File(p.join(tempDir.path, 'legacy.sqlite'));
      final old = AppDatabase(NativeDatabase(file));
      final oldRepo = DriftDocumentRepository(
        db: old,
        engine: engine,
        supportDirProvider: () async => tempDir,
      );
      final id = await oldRepo.createDocument(
        title: 'Legacy',
        drafts: [PageDraft(sourcePath: await writeSourceJpeg('legacy.jpg'))],
      );
      final before = (await oldRepo.getDocument(id))!.pages.single;
      await oldRepo.saveOcr(before.id, const [
        OcrLine(text: 'Unverified', quad: fullQuad, confidence: 1),
      ]);
      await old.customStatement('ALTER TABLE pages DROP COLUMN image_version');
      await old.customStatement(
        'ALTER TABLE pages DROP COLUMN ocr_image_version',
      );
      await old.customStatement('ALTER TABLE pages DROP COLUMN crop_paper');
      await old.customStatement('ALTER TABLE pages DROP COLUMN sheet_options');
      await old.customStatement('PRAGMA user_version = 1');
      await old.close();

      final migrated = AppDatabase(NativeDatabase(file));
      addTearDown(migrated.close);
      final row = await migrated.select(migrated.pages).getSingle();
      expect(row.documentId, id);
      expect(row.pagePath, before.pagePath);
      expect(row.imageVersion, 1);
      expect([
        row.ocrImageVersion,
        row.ocrText,
        row.ocrLines,
        row.ocrAt,
      ], everyElement(isNull));
    },
  );

  test('v2 migration keeps verified OCR and legacy page sizing', () async {
    final file = File(p.join(tempDir.path, 'version-two.sqlite'));
    final old = AppDatabase(NativeDatabase(file));
    final original = DriftDocumentRepository(
      db: old,
      engine: engine,
      supportDirProvider: () async => tempDir,
    );
    final id = await original.createDocument(drafts: [
      PageDraft(sourcePath: await writeSourceJpeg('v2.jpg')),
    ]);
    final page = (await original.getDocument(id))!.pages.single;
    await original.saveOcr(page.id, const [
      OcrLine(text: 'Verified', quad: fullQuad, confidence: 1),
    ]);
    await old.customStatement('ALTER TABLE pages DROP COLUMN crop_paper');
    await old.customStatement('ALTER TABLE pages DROP COLUMN sheet_options');
    await old.customStatement('PRAGMA user_version = 2');
    await old.close();

    final migrated = AppDatabase(NativeDatabase(file));
    addTearDown(migrated.close);
    final reopened = DriftDocumentRepository(
      db: migrated,
      engine: engine,
      supportDirProvider: () async => tempDir,
    );
    final loaded = (await reopened.getDocument(id))!.pages.single;
    expect(loaded.ocrText, 'Verified');
    expect(loaded.draft.printedSheet, isNull);
    expect(loaded.draft.paper, CropPaper.auto);
  });


  test('deleteDocuments removes rows and files on disk', () async {
    final src = await writeSourceJpeg('del.jpg');
    final docId = await repo.createDocument(
      title: 'Temp',
      drafts: [PageDraft(sourcePath: src)],
    );

    final docDir = Directory(p.join(tempDir.path, 'library', 'doc_$docId'));
    expect(await docDir.exists(), isTrue);

    await repo.deleteDocuments([docId]);

    expect(await repo.getDocument(docId), isNull);
    expect(await docDir.exists(), isFalse);
    expect(await repo.storageBytes(), 0);
  });

  test('search matches title and OCR text case-insensitively and sorts results', () async {
    final src = await writeSourceJpeg('s.jpg');
    final idB = await repo.createDocument(
      title: 'Beta Invoice',
      drafts: [PageDraft(sourcePath: src)],
    );
    final idA = await repo.createDocument(
      title: 'Alpha Memo',
      drafts: [PageDraft(sourcePath: src)],
    );
    final docB = (await repo.getDocument(idB))!;
    await repo.saveOcr(docB.pages.first.id, const [
      OcrLine(text: 'Total Amount Due: 420 USD', quad: fullQuad, confidence: 0.9),
    ]);

    final byTitle = await repo.watchDocuments(query: 'alpha').first;
    expect(byTitle.map((d) => d.id), [idA]);

    final byOcr = await repo.watchDocuments(query: 'amount due').first;
    expect(byOcr.map((d) => d.id), [idB]);

    final sortedAsc =
        await repo.watchDocuments(sort: DocumentSort.titleAsc).first;
    expect(sortedAsc.map((d) => d.title).toList(), [
      'Alpha Memo',
      'Beta Invoice',
    ]);
  });

  test('folders create, rename, filter, move, and delete back to all documents', () async {
    final src = await writeSourceJpeg('f.jpg');
    final folderId = await repo.createFolder('Taxes');
    await repo.renameFolder(folderId, 'Tax 2026');

    final folders = await repo.watchFolders().first;
    expect(folders.map((f) => f.name), ['Tax 2026']);

    final docId = await repo.createDocument(
      title: 'W2',
      drafts: [PageDraft(sourcePath: src)],
    );
    await repo.moveToFolder([docId], folderId);

    final inFolder = await repo.watchDocuments(folderId: folderId).first;
    expect(inFolder.map((d) => d.id), [docId]);

    await repo.deleteFolder(folderId);

    expect(await repo.watchFolders().first, isEmpty);
    final allDocs = await repo.watchDocuments().first;
    expect(allDocs.map((d) => d.id), [docId]);
    expect(allDocs.single.folderId, isNull);
  });

  test('failed render leaves no half-written rows or files', () async {
    final src1 = await writeSourceJpeg('ok1.jpg');
    final src2 = await writeSourceJpeg('fail2.jpg');

    // 1. Failing createDocument on 2nd page leaves 0 rows and 0 library files.
    engine.failOnRenderCall = 2;
    await expectLater(
      repo.createDocument(
        title: 'Broken',
        drafts: [PageDraft(sourcePath: src1), PageDraft(sourcePath: src2)],
      ),
      throwsA(isA<FileSystemException>()),
    );

    expect(await repo.watchDocuments().first, isEmpty);
    expect(await repo.storageBytes(), 0);
    final libDir = Directory(p.join(tempDir.path, 'library'));
    if (await libDir.exists()) {
      expect(await libDir.list(recursive: true).toList(), isEmpty);
    }

    // 2. Create a valid document, then fail addPages -> count and files unchanged.
    engine.failOnRenderCall = null;
    final docId = await repo.createDocument(
      title: 'Good',
      drafts: [PageDraft(sourcePath: src1)],
    );
    final docBefore = (await repo.getDocument(docId))!;
    await repo.saveOcr(docBefore.pages.first.id, const [
      OcrLine(text: 'Keep me', quad: fullQuad, confidence: 0.95),
    ]);

    final bytesBefore = await repo.storageBytes();
    engine.failOnRenderCall = engine.renderCount + 2;
    await expectLater(
      repo.addPages(docId, [
        PageDraft(sourcePath: src1),
        PageDraft(sourcePath: src2),
      ]),
      throwsA(isA<FileSystemException>()),
    );
    expect((await repo.getDocument(docId))!.pages, hasLength(1));
    expect(await repo.storageBytes(), bytesBefore);

    // 3. Failing updatePage preserves original page row, OCR, and files.
    engine.failOnRenderCall = engine.renderCount + 1;
    await expectLater(
      repo.updatePage(
        docBefore.pages.first.id,
        docBefore.pages.first.draft.copyWith(rotation: ScanRotation.deg180),
      ),
      throwsA(isA<FileSystemException>()),
    );
    final docAfterFail = (await repo.getDocument(docId))!;
    expect(docAfterFail.pages.single.draft.rotation, ScanRotation.deg0);
    expect(docAfterFail.pages.single.ocrText, 'Keep me');
    expect(await File(docAfterFail.pages.single.pagePath).exists(), isTrue);
    expect(await repo.storageBytes(), bytesBefore);
  });

  test('importImageFiles reports failed file by name and supports cancel', () async {
    final good = await writeSourceJpeg('good.jpg');
    final bad = await writeSourceJpeg('broken.jpg');
    final importEngine = _FailingImportEngine('broken.jpg');

    final result = await importImageFiles(
      engine: importEngine,
      inputPaths: [good, bad],
      tempDirProvider: () async => tempDir,
    );
    expect(result.cancelled, isFalse);
    expect(result.items, hasLength(1));
    expect(result.failedFiles, ['broken.jpg']);

    final cancelToken = ImportCancelToken()..cancel();
    final cancelled = await importImageFiles(
      engine: importEngine,
      inputPaths: [good],
      cancelToken: cancelToken,
      tempDirProvider: () async => tempDir,
    );
    expect(cancelled.cancelled, isTrue);
    expect(cancelled.items, isEmpty);
  });

  test('computePdfRenderSize targets 200 dpi and caps long edge at 2400 px', () {
    // Letter 612 x 792 pt at 200 dpi -> 1700 x 2200 px (under 2400).
    expect(computePdfRenderSize(612, 792), (1700, 2200));

    // Large A3 842 x 1191 pt at 200 dpi -> exceeds 2400, so long edge capped at 2400.
    final (w, h) = computePdfRenderSize(842, 1191);
    expect(h, 2400);
    expect(w, lessThan(h));
  });
}
