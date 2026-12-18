import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:scanworkshop/data/database.dart';
import 'package:scanworkshop/data/document_repository.dart';
import 'package:scanworkshop/engine/fake_scan_engine.dart';
import 'package:scanworkshop/engine/page_draft.dart';
import 'package:scanworkshop/engine/scan_engine.dart';
import 'package:scanworkshop/features/export/export_actions.dart';
import 'package:scanworkshop/features/export/export_service.dart';
import 'package:scanworkshop/features/export/export_workspace.dart';
import 'package:scanworkshop/features/ocr/ocr_service.dart';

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

class CapturingExportEngine extends FakeScanEngine {
  List<PdfPageSpec>? lastPdfPages;
  PdfExportOptions? lastPdfOptions;
  String? lastPdfOutputPath;
  Future<void> Function(String)? beforeOcrReturns;
  Future<void> Function()? afterPdfWritten;
  Future<void> Function(String path)? afterPageWritten;

  @override
  Future<List<OcrLine>> recognize(String imagePath) async {
    final result = await super.recognize(imagePath);
    await beforeOcrReturns?.call(imagePath);
    return result;
  }

  final List<
    ({
      String inputPath,
      String outputPath,
      ExportImageFormat format,
      int? maxLongEdge,
      int jpegQuality,
    })
  >
  exportedPageImages = [];

  @override
  Future<void> exportPdf({
    required List<PdfPageSpec> pages,
    required PdfExportOptions options,
    required String outputPath,
  }) async {
    lastPdfPages = pages;
    lastPdfOptions = options;
    lastPdfOutputPath = outputPath;
    await super.exportPdf(
      pages: pages,
      options: options,
      outputPath: outputPath,
    );
    await afterPdfWritten?.call();
  }

  @override
  Future<ImageInfo> exportPageImage({
    required String inputPath,
    required String outputPath,
    required ExportImageFormat format,
    int? maxLongEdge,
    int jpegQuality = 85,
  }) async {
    exportedPageImages.add((
      inputPath: inputPath,
      outputPath: outputPath,
      format: format,
      maxLongEdge: maxLongEdge,
      jpegQuality: jpegQuality,
    ));
    final info = await super.exportPageImage(
      inputPath: inputPath,
      outputPath: outputPath,
      format: format,
      maxLongEdge: maxLongEdge,
      jpegQuality: jpegQuality,
    );
    await afterPageWritten?.call(outputPath);
    return info;
  }
}

Map<String, List<int>> modelAssets() => {
  'assets/models/ppocrv5/det/inference.onnx': List.filled(128, 1),
  'assets/models/ppocrv5/rec/inference.onnx': List.filled(256, 2),
  'assets/models/ppocrv5/rec/inference.yml': List.filled(64, 3),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late Directory tempDir;
  late CapturingExportEngine engine;
  late DriftDocumentRepository repository;
  late ExportService service;
  late OcrService ocr;

  const recognisedLine = OcrLine(
    text: 'Recognised line',
    quad: fullQuad,
    confidence: 0.95,
  );

  setUp(() async {
    db = AppDatabase.inMemory();
    tempDir = await Directory.systemTemp.createTemp('sw_export_service_test_');
    engine = CapturingExportEngine()..lines = const [recognisedLine];
    repository = DriftDocumentRepository(
      db: db,
      engine: engine,
      supportDirProvider: () async => tempDir,
    );
    ocr = OcrService(
      engine: engine,
      repository: repository,
      assetBundle: FakeOcrAssetBundle(modelAssets()),
      supportDirectoryProvider: () async => tempDir,
    );
    service = ExportService(
      engine: engine,
      repository: repository,
      ocrService: ocr,
      tempDirectoryProvider: () async => tempDir,
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<int> createDocument() async {
    final source = File(p.join(tempDir.path, 'source.jpg'));
    await source.writeAsBytes(FakeScanEngine.tinyJpeg);
    return repository.createDocument(
      title: 'Export fixture',
      drafts: [
        PageDraft(sourcePath: source.path, filter: ScanFilter.blackWhite),
        PageDraft(sourcePath: source.path, filter: ScanFilter.enhance),
      ],
    );
  }

  Iterable<FileSystemEntity> exportDirectories() => tempDir.listSync().where(
    (entry) => p.basename(entry.path).startsWith('scanworkshop_export_'),
  );

  group('mobile file delivery', () {
    void mockPicker(
      TargetPlatform platform,
      Future<Object?> Function(MethodCall) handle,
    ) {
      const channel = MethodChannel('scanworkshop/files');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      debugDefaultTargetPlatformOverride = platform;
      messenger.setMockMethodCallHandler(channel, handle);
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        debugDefaultTargetPlatformOverride = null;
      });
    }

    Future<ExportResult> pdf(int id) => service.exportPdf(
      documentId: id,
      fileName: 'Book',
      pageSize: PdfPageSize.a4,
      includeTextLayer: false,
    );

    for (final action in ['cancel', 'save', 'edit']) {
      test('Android picker: $action before returning to the app', () async {
        final id = await createDocument();
        final result = await pdf(id);
        const destination = 'content://documents/book';
        final calls = <String>[];
        mockPicker(TargetPlatform.android, (call) async {
          calls.add(call.method);
          if (call.method == 'pickDestination') {
            expect(call.arguments['name'], 'Book.pdf');
            expect(call.arguments['mime'], 'application/pdf');
            if (action == 'cancel') return null;
            if (action == 'edit') {
              final page = (await repository.getDocument(id))!.pages.first;
              await repository.updatePage(
                page.id,
                page.draft.copyWith(rotation: ScanRotation.deg90),
              );
            }
            return destination;
          }
          expect(call.arguments['uri'], destination);
          expect(call.arguments['path'], result.files.single.path);
          return null;
        });
        if (action == 'edit') {
          await expectLater(saveExportResult(result), throwsStateError);
          expect(exportDirectories(), isEmpty);
        } else {
          expect(await saveExportResult(result), action == 'save');
        }
        expect(calls, [
          'pickDestination',
          if (action == 'save') 'writeDestination',
        ]);
      });
    }

    for (final name in [null, 'Book 2.pdf']) {
      test(
        'iOS export returns a confirmed name or cancellation: $name',
        () async {
          final result = await pdf(await createDocument());
          final calls = <String>[];
          mockPicker(TargetPlatform.iOS, (call) async {
            calls.add(call.method);
            expect(call.arguments['path'], result.files.single.path);
            return name;
          });
          expect(await saveExportResult(result), name != null);
          expect(result.workspace!.savedDisplayName, name);
          expect(calls, ['exportCopy']);
        },
      );
    }

    test(
      'same-name shares stay readable, then only our files expire',
      () async {
        final id = await createDocument();
        final attachments = <File>[];
        mockPicker(TargetPlatform.android, (call) async {
          expect(call.method, 'shareExports');
          attachments.add(File(call.arguments['paths'].single as String));
          return false; // The OS cannot confirm whether a reader was selected.
        });
        for (var i = 0; i < 2; i++) {
          expect(await shareExportResult(await pdf(id)), isFalse);
        }
        expect(attachments, hasLength(2));
        expect(attachments.first.path, isNot(attachments.last.path));
        final other = await File(
          p.join(attachments.first.parent.path, 'unrelated.pdf'),
        ).writeAsString('keep');
        final now = DateTime.now();
        for (final hours in [23, 25]) {
          await ExportWorkspace.expireOldShares(
            root: tempDir,
            now: now.add(Duration(hours: hours)),
          );
          for (final file in attachments) {
            expect(await file.exists(), hours == 23);
          }
          expect(await other.readAsString(), 'keep');
        }
      },
    );
  });

  test('PDF export maps pages, bilevel, page size and metadata without a text layer', () async {
    final documentId = await createDocument();

    final result = await service.exportPdf(
      documentId: documentId,
      fileName: ' My export.pdf ',
      pageSize: PdfPageSize.letter,
      includeTextLayer: false,
    );

    expect(engine.calls.where((call) => call == 'recognize'), isEmpty);
    expect(engine.calls.where((call) => call == 'loadOcr'), isEmpty);
    expect(result.files.single.fileName, 'My export.pdf');
    expect(result.pageCount, 2);
    expect(result.sizeBytes, greaterThan(0));
    expect(File(result.files.single.path).existsSync(), isTrue);

    final pages = engine.lastPdfPages!;
    expect(pages, hasLength(2));
    expect(pages[0].bilevel, isTrue);
    expect(pages[1].bilevel, isFalse);
    expect(pages.every((page) => page.lines.isEmpty), isTrue);

    final options = engine.lastPdfOptions!;
    expect(options.pageSize, PdfPageSize.letter);
    expect(options.marginPt, 0);
    expect(options.title, 'Export fixture');
    expect(
      options.creationDate,
      matches(RegExp("^[0-9]{14}[+-][0-9]{2}'[0-9]{2}'")),
    );
    expect(engine.lastPdfOutputPath, result.files.single.path);
  });

  test(
    'PDF text layer recognises missing pages and passes OCR lines',
    () async {
      final documentId = await createDocument();
      final document = await repository.getDocument(documentId);
      await repository.saveOcr(document!.pages.first.id, const [
        OcrLine(text: 'Already stored', quad: fullQuad, confidence: 0.99),
      ]);
      engine.calls.clear();

      await service.exportPdf(
        documentId: documentId,
        fileName: 'searchable',
        pageSize: PdfPageSize.a5,
        includeTextLayer: true,
      );

      expect(engine.calls.where((call) => call == 'loadOcr'), hasLength(1));
      expect(engine.calls.where((call) => call == 'recognize'), hasLength(1));

      final pages = engine.lastPdfPages!;
      expect(pages[0].lines.single.text, 'Already stored');
      expect(pages[1].lines.single.text, 'Recognised line');
      expect(pages[0].bilevel, isTrue);
      expect(pages[1].bilevel, isFalse);
      expect(engine.lastPdfOptions!.pageSize, PdfPageSize.a5);
    },
  );

  test('file names are sanitised and PDF dates include a time zone offset', () {
    expect(sanitizeExportFileName(r' a/b:c*d?"e|f '), 'a-b-c-d-e-f');
    expect(sanitizeExportFileName('   '), 'document');
    expect(
      formatPdfCreationDate(DateTime(2024, 5, 6, 7, 8, 9)),
      matches(RegExp("^[0-9]{14}[+-][0-9]{2}'[0-9]{2}'")),
    );
  });

  test(
    'a crop discards delayed OCR before searchable PDF and TXT export',
    () async {
      final id = await createDocument();
      final before = (await repository.getDocument(id))!.pages.first;
      final started = Completer<String>();
      final resume = Completer<void>();
      engine.lines = const [
        OcrLine(text: 'PRIVATE', quad: fullQuad, confidence: 1),
      ];
      engine.beforeOcrReturns = (path) async {
        engine.beforeOcrReturns = null;
        started.complete(path);
        await resume.future;
      };
      final background = ocr.recognizeDocumentInBackground(id);
      expect(await started.future, before.pagePath);
      const topHalf = ScanQuad(
        tl: ScanPoint(x: 0, y: 0),
        tr: ScanPoint(x: 1, y: 0),
        bl: ScanPoint(x: 0, y: 0.5),
        br: ScanPoint(x: 1, y: 0.5),
      );
      await repository.updatePage(
        before.id,
        before.draft.copyWith(quad: topHalf),
      );
      engine.lines = const [recognisedLine];
      resume.complete();
      await background;

      final cropped = (await repository.getDocument(id))!.pages.first;
      expect(cropped.imageVersion, before.imageVersion + 1);
      final raw = await (db.select(
        db.pages,
      )..where((t) => t.id.equals(before.id))).getSingle();
      expect(raw.ocrText, isNull);
      expect(raw.ocrImageVersion, isNull);

      await service.exportPdf(
        documentId: id,
        fileName: 'cropped',
        pageSize: PdfPageSize.a4,
        includeTextLayer: true,
      );
      expect(engine.lastPdfPages!.first.imagePath, cropped.pagePath);
      expect(engine.lastPdfPages!.first.lines.single.text, recognisedLine.text);
    },
  );

  for (final format in [ExportFormat.pdf]) {
    test(
      '$format re-recognises cached text with the wrong image version',
      () async {
        final id = await createDocument();
        await db.customStatement(
          'UPDATE pages SET ocr_image_version = image_version - 1, '
          'ocr_text = ?, ocr_lines = ?',
          [
            'PRIVATE',
            encodeOcrLines(const [
              OcrLine(text: 'PRIVATE', quad: fullQuad, confidence: 1),
            ]),
          ],
        );
        expect(
          await repository.watchDocuments(query: 'PRIVATE').first,
          isEmpty,
        );
        expect(
          (await repository.watchDocument(id).first)!.pages.first.ocrText,
          isNull,
        );
        if (format == ExportFormat.pdf) {
          await service.exportPdf(
            documentId: id,
            fileName: 'versioned',
            pageSize: PdfPageSize.a4,
            includeTextLayer: true,
          );
          expect(engine.lastPdfPages!.map((p) => p.lines.single.text), [
            recognisedLine.text,
            recognisedLine.text,
          ]);
        }
        expect(engine.calls.where((call) => call == 'recognize'), hasLength(2));
      },
    );
  }

  for (final includeText in [false, true]) {
    test(
      'a PDF edited after encoding is discarded (text layer $includeText)',
      () async {
        final id = await createDocument();
        final page = (await repository.getDocument(id))!.pages.first;
        engine.afterPdfWritten = () => repository.updatePage(
          page.id,
          page.draft.copyWith(rotation: ScanRotation.deg90),
        );
        await expectLater(
          service.exportPdf(
            documentId: id,
            fileName: 'superseded',
            pageSize: PdfPageSize.a4,
            includeTextLayer: includeText,
          ),
          throwsStateError,
        );
        expect(exportDirectories(), isEmpty);
      },
    );
  }

  for (final format in [ExportFormat.jpg, ExportFormat.png]) {
    test(
      '$format rejects a crop committed after writing the first image',
      () async {
        final id = await createDocument();
        final first = (await repository.getDocument(id))!.pages.first;
        final otherExport = await service.exportJpg(
          documentId: id,
          fileName: 'keep',
        );
        late Directory rejectedDirectory;
        engine.afterPageWritten = (path) async {
          engine.afterPageWritten = null;
          expect(File(path).existsSync(), isTrue);
          rejectedDirectory = File(path).parent;
          await repository.updatePage(
            first.id,
            first.draft.copyWith(
              quad: const ScanQuad(
                tl: ScanPoint(x: 0, y: 0),
                tr: ScanPoint(x: 1, y: 0),
                bl: ScanPoint(x: 0, y: .5),
                br: ScanPoint(x: 1, y: .5),
              ),
            ),
          );
        };
        await expectLater(
          format == ExportFormat.jpg
              ? service.exportJpg(
                  documentId: id,
                  fileName: 'batch',
                  compression: ExportCompression.compact,
                )
              : service.exportPng(documentId: id, fileName: 'batch'),
          throwsStateError,
        );
        expect(engine.exportedPageImages, hasLength(2));
        expect(rejectedDirectory.existsSync(), isFalse);
        expect(
          otherExport.files.every((f) => File(f.path).existsSync()),
          isTrue,
        );
      },
    );
  }

  test('an encoder error after writing part of a batch discards the entire directory', () async {
    final id = await createDocument();
    engine.afterPageWritten = (path) async {
      if (engine.exportedPageImages.length == 2) {
        throw const FileSystemException();
      }
    };
    await expectLater(
      service.exportPng(documentId: id, fileName: 'partial'),
      throwsA(isA<FileSystemException>()),
    );
    expect(exportDirectories(), isEmpty);
  });

  test(
    'deletion while choosing a save location invalidates an original JPG batch',
    () async {
      final id = await createDocument();
      final result = await service.exportJpg(
        documentId: id,
        fileName: 'original',
      );
      final doc = (await repository.getDocument(id))!;
      await repository.deletePages([doc.pages.last.id]);
      await expectLater(result.verifyBeforeDelivery!(), throwsStateError);
      expect(exportDirectories(), isEmpty);
    },
  );

  test(
    'PDF compression presets map to exact pixel caps and JPEG qualities',
    () async {
      final documentId = await createDocument();

      for (final preset in ExportCompression.values) {
        await service.exportPdf(
          documentId: documentId,
          fileName: 'preset_${preset.name}',
          pageSize: PdfPageSize.a4,
          includeTextLayer: false,
          compression: preset,
        );
        expect(engine.lastPdfOptions!.maxLongEdge, preset.maxLongEdge);
        expect(engine.lastPdfOptions!.jpegQuality, preset.jpegQuality);
      }
    },
  );

  test('JPG and PNG exports apply compression presets consistently', () async {
    final documentId = await createDocument();

    // Original JPG copies untouched without re-encoding.
    engine.exportedPageImages.clear();
    final origJpg = await service.exportJpg(
      documentId: documentId,
      fileName: 'doc',
      compression: ExportCompression.original,
    );
    expect(origJpg.files, hasLength(2));
    expect(engine.exportedPageImages, isEmpty);

    // Balanced & compact JPG re-encode via core with pixel cap & quality.
    for (final preset in [
      ExportCompression.balanced,
      ExportCompression.compact,
    ]) {
      engine.exportedPageImages.clear();
      final res = await service.exportJpg(
        documentId: documentId,
        fileName: 'doc',
        compression: preset,
      );
      expect(res.files, hasLength(2));
      expect(engine.exportedPageImages, hasLength(2));
      for (final call in engine.exportedPageImages) {
        expect(call.format, ExportImageFormat.jpg);
        expect(call.maxLongEdge, preset.maxLongEdge);
        expect(call.jpegQuality, preset.jpegQuality);
      }
    }

    // PNG exports every page losslessly and honours pixel caps.
    for (final preset in ExportCompression.values) {
      engine.exportedPageImages.clear();
      final res = await service.exportPng(
        documentId: documentId,
        fileName: 'lossless.png',
        compression: preset,
      );
      expect(res.format, ExportFormat.png);
      expect(res.files, hasLength(2));
      expect(res.files[0].fileName, 'lossless_001.png');
      expect(res.files[1].fileName, 'lossless_002.png');
      expect(res.files.every((f) => f.mimeType == 'image/png'), isTrue);
      expect(engine.exportedPageImages, hasLength(2));
      for (final call in engine.exportedPageImages) {
        expect(call.format, ExportImageFormat.png);
        expect(call.maxLongEdge, preset.maxLongEdge);
      }
    }
  });
}
