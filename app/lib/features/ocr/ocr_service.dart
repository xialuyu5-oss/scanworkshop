import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../data/document_repository.dart';
import '../../engine/engine_provider.dart';
import '../../engine/scan_engine.dart';

/// Asset bundle used to extract the bundled recognition models.
/// Tests override this with a small fake bundle.
final ocrAssetBundleProvider = Provider<AssetBundle>((ref) => rootBundle);

/// Provides the on-device text recognition service.
final ocrServiceProvider = Provider<OcrService>((ref) {
  return OcrService(
    engine: ref.watch(scanEngineProvider),
    repository: ref.watch(documentRepositoryProvider),
    assetBundle: ref.watch(ocrAssetBundleProvider),
    supportDirectoryProvider: () => ref.read(supportDirectoryProvider),
  );
});

/// Progress of one recognition run over the pages that still need text.
class OcrProgress {
  const OcrProgress({required this.completed, required this.total});

  final int completed;
  final int total;

  double get fraction => total == 0 ? 1 : completed / total;
}

/// Cancellation handle for a recognition run.
class OcrCancelToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() {
    _cancelled = true;
  }
}

/// Result of a recognition run.
class OcrRecognitionResult {
  const OcrRecognitionResult({
    required this.recognizedPages,
    required this.pagesNeedingRecognition,
    required this.cancelled,
  });

  final int recognizedPages;
  final int pagesNeedingRecognition;
  final bool cancelled;
}

/// Base type for recognition failures the UI can explain.
sealed class OcrException implements Exception {
  const OcrException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The application build does not contain one or more bundled model files.
class OcrModelsMissingException extends OcrException {
  const OcrModelsMissingException(this.missingAssets)
    : super('Recognition models are missing');

  final List<String> missingAssets;
}

/// The requested document does not exist in the repository.
class OcrDocumentMissingException extends OcrException {
  const OcrDocumentMissingException(this.documentId)
    : super('Document does not exist');

  final int documentId;
}

/// Copies the bundled PP-OCR models into application support on first use,
/// loads them once in the engine, and stores recognised text per page.
class OcrService {
  OcrService({
    required ScanEngine engine,
    required DocumentRepository repository,
    required AssetBundle assetBundle,
    required Future<Directory> Function() supportDirectoryProvider,
  }) : this._(
         engine: engine,
         repository: repository,
         assetBundle: assetBundle,
         supportDirectoryProvider: supportDirectoryProvider,
       );

  OcrService._({
    required this._engine,
    required this._repository,
    required this._assetBundle,
    required this._supportDirectoryProvider,
  });

  static const _modelFiles = <String, String>{
    'assets/models/ppocrv5/det/inference.onnx': 'det/inference.onnx',
    'assets/models/ppocrv5/rec/inference.onnx': 'rec/inference.onnx',
    'assets/models/ppocrv5/rec/inference.yml': 'rec/inference.yml',
  };

  final ScanEngine _engine;
  final DocumentRepository _repository;
  final AssetBundle _assetBundle;
  final Future<Directory> Function() _supportDirectoryProvider;

  Future<void>? _loadingModels;
  final Map<int, Future<OcrRecognitionResult>> _activeJobs = {};
  final Map<int, OcrCancelToken> _activeTokens = {};

  /// Whether a recognition job for [documentId] is currently running.
  bool isRecognizing(int documentId) => _activeJobs.containsKey(documentId);

  /// Cancels the active recognition job for [documentId], if there is one.
  void cancel(int documentId) {
    _activeTokens[documentId]?.cancel();
  }

  /// Extracts missing or stale model files and calls `ScanEngine.loadOcr` once.
  Future<void> ensureModelsLoaded() async {
    if (_engine.isOcrLoaded) return;
    final running = _loadingModels;
    if (running != null) return running;

    final future = _extractAndLoadModels();
    _loadingModels = future;
    try {
      await future;
    } finally {
      if (identical(_loadingModels, future)) {
        _loadingModels = null;
      }
    }
  }

  /// Recognises every page without text in document order, one page at a time.
  ///
  /// Pass [force] to recognise pages again even when they already have text.
  /// Cancellation is cooperative between pages and before storing a page.
  Future<OcrRecognitionResult> recognizeDocument(
    int documentId, {
    void Function(OcrProgress progress)? onProgress,
    OcrCancelToken? cancelToken,
    bool force = false,
  }) async {
    final existing = _activeJobs[documentId];
    if (existing != null) return existing;

    final jobToken = OcrCancelToken();
    final future = _recognizeDocument(
      documentId,
      onProgress: onProgress,
      externalToken: cancelToken,
      jobToken: jobToken,
      force: force,
    );
    _activeJobs[documentId] = future;
    _activeTokens[documentId] = jobToken;

    try {
      return await future;
    } finally {
      if (identical(_activeJobs[documentId], future)) {
        _activeJobs.remove(documentId)?.ignore();
      }
      if (identical(_activeTokens[documentId], jobToken)) {
        _activeTokens.remove(documentId);
      }
    }
  }

  /// Best-effort background recognition used after a document is created.
  /// Model and recognition failures are intentionally not surfaced here.
  Future<void> recognizeDocumentInBackground(int documentId) async {
    try {
      await recognizeDocument(documentId);
    } catch (_) {
      // Background recognition must never interrupt scanning or editing.
    }
  }

  Future<OcrRecognitionResult> _recognizeDocument(
    int documentId, {
    required void Function(OcrProgress progress)? onProgress,
    required OcrCancelToken? externalToken,
    required OcrCancelToken jobToken,
    required bool force,
  }) async {
    bool cancelled() =>
        jobToken.isCancelled || (externalToken?.isCancelled ?? false);

    final document = await _repository.getDocument(documentId);
    if (document == null) throw OcrDocumentMissingException(documentId);

    final targets = document.pages
        .where((page) => force || page.ocrText == null)
        .toList(growable: false);
    var completed = 0;
    var recognized = 0;

    void emitProgress() {
      onProgress?.call(
        OcrProgress(completed: completed, total: targets.length),
      );
    }

    emitProgress();
    if (targets.isEmpty || cancelled()) {
      return OcrRecognitionResult(
        recognizedPages: recognized,
        pagesNeedingRecognition: targets.length,
        cancelled: cancelled(),
      );
    }

    await ensureModelsLoaded();

    for (final page in targets) {
      if (cancelled()) {
        return OcrRecognitionResult(
          recognizedPages: recognized,
          pagesNeedingRecognition: targets.length,
          cancelled: true,
        );
      }

      final lines = await _recognizePage(page);
      if (cancelled()) {
        return OcrRecognitionResult(
          recognizedPages: recognized,
          pagesNeedingRecognition: targets.length,
          cancelled: true,
        );
      }

      if (lines != null &&
          await _repository.saveOcrForVersion(
            page.id,
            page.imageVersion,
            lines,
          )) {
        recognized++;
      }
      completed += 1;
      emitProgress();
    }

    return OcrRecognitionResult(
      recognizedPages: recognized,
      pagesNeedingRecognition: targets.length,
      cancelled: false,
    );
  }

  Future<List<OcrLine>?> _recognizePage(DocPage page) async {
    try {
      return await _engine.recognize(page.pagePath);
    } catch (_) {
      // An edit can remove the old file before the engine opens it.
      final latest = await _repository.getDocument(page.documentId);
      if (latest != null &&
          latest.pages.any(
            (p) => p.id == page.id && p.imageVersion == page.imageVersion,
          )) {
        rethrow;
      }
      return null;
    }
  }

  Future<void> _extractAndLoadModels() async {
    final loaded = <String, ByteData>{};
    final missing = <String>[];

    for (final assetKey in _modelFiles.keys) {
      try {
        loaded[assetKey] = await _assetBundle.load(assetKey);
      } catch (_) {
        missing.add(assetKey);
      }
    }

    if (missing.isNotEmpty) {
      throw OcrModelsMissingException(List.unmodifiable(missing));
    }

    final support = await _supportDirectoryProvider();
    final modelsRoot = Directory(p.join(support.path, 'models', 'ppocrv5'));

    for (final entry in _modelFiles.entries) {
      final data = loaded[entry.key]!;
      final target = File(p.join(modelsRoot.path, entry.value));
      await target.parent.create(recursive: true);
      final expectedLength = data.lengthInBytes;
      if (await target.exists() && await target.length() == expectedLength) {
        continue;
      }
      await target.writeAsBytes(Uint8List.sublistView(data), flush: true);
    }

    await _engine.loadOcr(modelsRoot.path);
  }
}
