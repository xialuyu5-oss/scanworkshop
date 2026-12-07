import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:scanworkshop/data/database.dart';
import 'package:scanworkshop/data/document_repository.dart';
import 'package:scanworkshop/engine/fake_scan_engine.dart';
import 'package:scanworkshop/engine/page_draft.dart';
import 'package:scanworkshop/engine/scan_engine.dart';
import 'package:scanworkshop/features/ocr/ocr_service.dart';

class FakeOcrAssetBundle extends AssetBundle {
  FakeOcrAssetBundle(this.assets);

  final Map<String, List<int>> assets;
  final Map<String, int> loadCounts = {};

  @override
  Future<ByteData> load(String key) async {
    final bytes = assets[key];
    if (bytes == null) {
      throw StateError('Missing test asset $key');
    }
    loadCounts[key] = (loadCounts[key] ?? 0) + 1;
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}

class CancellingRecognizeEngine extends FakeScanEngine {
  OcrCancelToken? token;
  int recognizeCount = 0;

  @override
  Future<List<OcrLine>> recognize(String imagePath) async {
    recognizeCount += 1;
    token?.cancel();
    return super.recognize(imagePath);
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
    tempDir = await Directory.systemTemp.createTemp('sw_ocr_service_test_');
    engine = FakeScanEngine(
      lines: const [
        OcrLine(text: ' recognised text ', quad: fullQuad, confidence: 0.9),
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

  Future<int> createDocument(int pageCount) async {
    final source = File(p.join(tempDir.path, 'source.jpg'));
    await source.writeAsBytes(FakeScanEngine.tinyJpeg);
    return repository.createDocument(
      title: 'OCR fixture',
      drafts: List.generate(
        pageCount,
        (_) => PageDraft(sourcePath: source.path),
      ),
    );
  }

  OcrService serviceWith(AssetBundle bundle, {ScanEngine? scanEngine}) {
    return OcrService(
      engine: scanEngine ?? engine,
      repository: repository,
      assetBundle: bundle,
      supportDirectoryProvider: () async => tempDir,
    );
  }

  test('extracts model files once and loads OCR once', () async {
    final bundle = FakeOcrAssetBundle(modelAssets());
    final service = serviceWith(bundle);
    final documentId = await createDocument(1);

    await service.recognizeDocument(documentId);
    await service.recognizeDocument(documentId, force: true);

    for (final entry in modelAssets().entries) {
      expect(bundle.loadCounts[entry.key], 1);
    }
    expect(engine.calls.where((call) => call == 'loadOcr'), hasLength(1));

    final root = p.join(tempDir.path, 'models', 'ppocrv5');
    expect(await File(p.join(root, 'det', 'inference.onnx')).length(), 128);
    expect(await File(p.join(root, 'rec', 'inference.onnx')).length(), 256);
    expect(await File(p.join(root, 'rec', 'inference.yml')).length(), 64);
  });

  test('missing model assets raise a typed error', () async {
    final service = serviceWith(FakeOcrAssetBundle(const {}));
    final documentId = await createDocument(1);

    await expectLater(
      service.recognizeDocument(documentId),
      throwsA(isA<OcrModelsMissingException>()),
    );
    expect(engine.isOcrLoaded, isFalse);
  });

  test('reports progress and stores recognised text page by page', () async {
    final service = serviceWith(FakeOcrAssetBundle(modelAssets()));
    final documentId = await createDocument(2);
    final events = <OcrProgress>[];

    final result = await service.recognizeDocument(
      documentId,
      onProgress: events.add,
    );

    expect(result.cancelled, isFalse);
    expect(result.recognizedPages, 2);
    expect(events, hasLength(3));
    expect(events.first.completed, 0);
    expect(events.first.total, 2);
    expect(events.last.completed, 2);
    expect(events.last.total, 2);
    expect(engine.calls.where((call) => call == 'recognize'), hasLength(2));

    final document = await repository.getDocument(documentId);
    expect(
      document!.pages.every((page) => page.ocrText == ' recognised text '),
      isTrue,
    );
    expect(document.pages.every((page) => page.ocrLines?.length == 1), isTrue);
  });

  test(
    'cooperative cancellation stops before storing the current page',
    () async {
      final cancellingEngine = CancellingRecognizeEngine()
        ..lines = const [
          OcrLine(text: 'text', quad: fullQuad, confidence: 0.9),
        ];
      final service = serviceWith(
        FakeOcrAssetBundle(modelAssets()),
        scanEngine: cancellingEngine,
      );
      final documentId = await createDocument(2);
      final token = OcrCancelToken();
      cancellingEngine.token = token;

      final result = await service.recognizeDocument(
        documentId,
        cancelToken: token,
      );

      expect(result.cancelled, isTrue);
      expect(result.recognizedPages, 0);
      expect(cancellingEngine.recognizeCount, 1);
      final document = await repository.getDocument(documentId);
      expect(document!.pages.every((page) => page.ocrText == null), isTrue);
    },
  );
}
