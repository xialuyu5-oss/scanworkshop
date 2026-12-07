import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../engine/engine_provider.dart';
import '../engine/page_draft.dart';
import '../engine/card_sheet_format.dart';
import '../engine/scan_engine.dart';
import 'database.dart';
import 'models.dart';
import 'settings.dart';

export 'models.dart';

/// Maximum long edge in pixels for rendered document pages.
const int maxPageLongEdge = 3000;

/// Maximum long edge in pixels for page thumbnails.
const int pageThumbnailLongEdge = 400;

/// Provides the application support directory where document files are stored.
/// Override in tests with a temporary directory.
final supportDirectoryProvider = Provider<Future<Directory>>(
  (ref) => getApplicationSupportDirectory(),
);

/// Provides the local document repository.
final documentRepositoryProvider = Provider<DocumentRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final engine = ref.watch(scanEngineProvider);
  return DriftDocumentRepository(
    db: db,
    engine: engine,
    supportDirProvider: () => ref.read(supportDirectoryProvider),
  );
});

/// Persistent store for scanned documents, pages, folders, and OCR text.
abstract interface class DocumentRepository {
  Stream<List<DocumentSummary>> watchDocuments({
    int? folderId,
    String query = '',
    DocumentSort sort = DocumentSort.updatedDesc,
  });

  Stream<DocumentDetail?> watchDocument(int id);

  Future<DocumentDetail?> getDocument(int id);

  /// Renders every draft (page + thumbnail) and stores the document.
  /// Title defaults to a dated name.
  Future<int> createDocument({
    String? title,
    required List<PageDraft> drafts,
    int? folderId,
  });

  Future<void> addPages(int documentId, List<PageDraft> drafts);

  /// Re-renders one page after its crop / rotation / filter changed; clears its OCR.
  Future<void> updatePage(int pageId, PageDraft draft);

  /// Saves a draft based on [imageVersion]. Throws [PageVersionConflict] if
  /// the page was edited or deleted since that version was opened.
  Future<void> updatePageForVersion(
    int pageId,
    int imageVersion,
    PageDraft draft,
  );

  Future<void> reorderPages(int documentId, List<int> pageIdsInOrder);

  Future<void> deletePages(List<int> pageIds);

  Future<void> renameDocument(int id, String title);

  Future<void> deleteDocuments(List<int> ids);

  Future<void> moveToFolder(List<int> documentIds, int? folderId);

  /// Saves text for the initial rendering. Edited pages require their version.
  Future<void> saveOcr(int pageId, List<OcrLine> lines);

  /// Stores text only if the page still has the image used for recognition.
  Future<bool> saveOcrForVersion(
    int pageId,
    int imageVersion,
    List<OcrLine> lines,
  );

  Stream<List<Folder>> watchFolders();

  Future<int> createFolder(String name);

  Future<void> renameFolder(int id, String name);

  /// Deletes the folder and moves its documents back to "all documents".
  Future<void> deleteFolder(int id);

  /// Total bytes currently used by stored document files on disk.
  Future<int> storageBytes();
}

/// The page version used to prepare an edit is no longer current.
class PageVersionConflict extends StateError {
  PageVersionConflict(int pageId) : super('Page $pageId is no longer current');
}

/// Drift-backed implementation of [DocumentRepository].
class DriftDocumentRepository implements DocumentRepository {
  DriftDocumentRepository({
    required this._db,
    required this._engine,
    required this._supportDirProvider,
  });

  final AppDatabase _db;
  final ScanEngine _engine;
  final Future<Directory> Function() _supportDirProvider;

  int _nonce = 0;

  String _nextStem() {
    _nonce += 1;
    final micros = DateTime.now().microsecondsSinceEpoch;
    return 'p_${micros}_$_nonce';
  }

  Future<Directory> _libraryRoot() async {
    final support = await _supportDirProvider();
    return Directory(p.join(support.path, 'library'));
  }

  Future<Directory> _docDir(int documentId) async {
    final root = await _libraryRoot();
    return Directory(p.join(root.path, 'doc_$documentId'));
  }

  @override
  Stream<List<DocumentSummary>> watchDocuments({
    int? folderId,
    String query = '',
    DocumentSort sort = DocumentSort.updatedDesc,
  }) {
    final trimmed = query.trim();
    final whereClauses = <String>[];
    final variables = <Variable<Object>>[];

    if (folderId != null) {
      whereClauses.add('d.folder_id = ?');
      variables.add(Variable.withInt(folderId));
    }

    if (trimmed.isNotEmpty) {
      final pattern = '%${_escapeLike(trimmed)}%';
      whereClauses.add(
        '(d.title LIKE ? ESCAPE \'\\\' COLLATE NOCASE '
        'OR EXISTS (SELECT 1 FROM pages p '
        'WHERE p.document_id = d.id '
        'AND p.ocr_image_version = p.image_version '
        'AND p.ocr_text LIKE ? ESCAPE \'\\\' COLLATE NOCASE))',
      );
      variables.add(Variable.withString(pattern));
      variables.add(Variable.withString(pattern));
    }

    final whereSql =
        whereClauses.isEmpty ? '' : 'WHERE ${whereClauses.join(' AND ')}';

    final orderSql = switch (sort) {
      DocumentSort.updatedDesc => 'ORDER BY d.updated_at DESC, d.id DESC',
      DocumentSort.createdDesc => 'ORDER BY d.created_at DESC, d.id DESC',
      DocumentSort.titleAsc => 'ORDER BY d.title COLLATE NOCASE ASC, d.id ASC',
    };

    final sql = '''
SELECT
  d.id,
  d.title,
  d.folder_id,
  d.updated_at,
  (SELECT COUNT(*) FROM pages p WHERE p.document_id = d.id) AS page_count,
  (SELECT p.thumb_path FROM pages p WHERE p.document_id = d.id ORDER BY p.position ASC, p.id ASC LIMIT 1) AS cover_thumb_path
FROM documents d
$whereSql
$orderSql
''';

    return _db
        .customSelect(
          sql,
          variables: variables,
          readsFrom: {_db.documents, _db.pages},
        )
        .watch()
        .asyncMap((rows) async {
      final root = await _libraryRoot();
      final results = <DocumentSummary>[];
      for (final row in rows) {
        final id = row.read<int>('id');
        final docDir = Directory(p.join(root.path, 'doc_$id'));
        final sizeBytes = _directoryBytesSync(docDir);
        results.add(
          DocumentSummary(
            id: id,
            title: row.read<String>('title'),
            folderId: row.readNullable<int>('folder_id'),
            updatedAt: row.read<DateTime>('updated_at'),
            pageCount: row.read<int>('page_count'),
            coverThumbPath: row.readNullable<String>('cover_thumb_path'),
            sizeBytes: sizeBytes,
          ),
        );
      }
      return results;
    });
  }

  @override
  Stream<DocumentDetail?> watchDocument(int id) =>
      _documentRows(id).watch().map(_mapDetailRows);

  @override
  Future<DocumentDetail?> getDocument(int id) async =>
      _mapDetailRows(await _documentRows(id).get());

  Selectable<QueryRow> _documentRows(int id) {
    final sql = '''
SELECT
  d.id AS d_id,
  d.title AS d_title,
  d.folder_id AS d_folder_id,
  d.created_at AS d_created_at,
  d.updated_at AS d_updated_at,
  p.id AS p_id,
  p.position AS p_position,
  p.source_path AS p_source_path,
  p.page_path AS p_page_path,
  p.image_version AS p_image_version,
  p.thumb_path AS p_thumb_path,
  p.width AS p_width,
  p.height AS p_height,
  p.quad AS p_quad,
  p.crop_paper AS p_crop_paper,
  p.sheet_options AS p_sheet_options,
  p.rotation AS p_rotation,
  p.filter AS p_filter,
  p.brightness AS p_brightness,
  p.contrast AS p_contrast,
  p.ocr_text AS p_ocr_text,
  p.ocr_image_version AS p_ocr_image_version,
  p.ocr_lines AS p_ocr_lines
FROM documents d
LEFT JOIN pages p ON p.document_id = d.id
WHERE d.id = ?
ORDER BY p.position ASC, p.id ASC
''';

    return _db.customSelect(
      sql,
      variables: [Variable.withInt(id)],
      readsFrom: {_db.documents, _db.pages},
    );
  }

  @override
  Future<int> createDocument({
    String? title,
    required List<PageDraft> drafts,
    int? folderId,
  }) async {
    final now = DateTime.now();
    final effectiveTitle =
        (title == null || title.trim().isEmpty) ? _defaultTitle(now) : title.trim();
    final quality = await readJpegQualityFromDb(_db);
    final root = await _libraryRoot();
    final stagingDir = Directory(p.join(root.path, '.tmp_${_nextStem()}'));

    final staged = <_StagedPage>[];
    if (drafts.isNotEmpty) {
      await stagingDir.create(recursive: true);
    }

    try {
      for (final draft in drafts) {
        staged.add(await _renderIntoStaging(draft, stagingDir, quality));
      }

      Directory? createdDocDir;
      try {
        final docId = await _db.transaction(() async {
          final id = await _db.into(_db.documents).insert(
                DocumentsCompanion.insert(
                  title: effectiveTitle,
                  folderId: Value(folderId),
                  createdAt: now,
                  updatedAt: now,
                ),
              );

          final targetDir = Directory(p.join(root.path, 'doc_$id'));
          await targetDir.create(recursive: true);
          createdDocDir = targetDir;

          for (var i = 0; i < staged.length; i++) {
            final item = staged[i];
            final finalSrc = p.join(targetDir.path, item.srcFileName);
            final finalPage = p.join(targetDir.path, item.pageFileName);
            final finalThumb = p.join(targetDir.path, item.thumbFileName);

            await _moveFile(item.stagedSrcPath, finalSrc);
            await _moveFile(item.stagedPagePath, finalPage);
            await _moveFile(item.stagedThumbPath, finalThumb);

            await _db.into(_db.pages).insert(
                  PagesCompanion.insert(
                    documentId: id,
                    position: i,
                    sourcePath: finalSrc,
                    pagePath: finalPage,
                    thumbPath: finalThumb,
                    width: item.width,
                    height: item.height,
                    quad: encodeQuad(item.draft.quad),
                    cropPaper: Value(item.draft.paper.name),
                    sheetOptions: Value(_encodeSheet(item.draft)),
                    rotation: _rotationToDegrees(item.draft.rotation),
                    filter: item.draft.filter.name,
                    brightness: item.draft.brightness,
                    contrast: item.draft.contrast,
                  ),
                );
          }

          return id;
        });

        await _safeDeleteDir(stagingDir);
        return docId;
      } catch (_) {
        if (createdDocDir != null) {
          await _safeDeleteDir(createdDocDir!);
        }
        rethrow;
      }
    } catch (_) {
      await _safeDeleteDir(stagingDir);
      rethrow;
    }
  }

  @override
  Future<void> addPages(int documentId, List<PageDraft> drafts) async {
    if (drafts.isEmpty) return;

    final existing = await (_db.select(_db.documents)
          ..where((t) => t.id.equals(documentId)))
        .getSingleOrNull();
    if (existing == null) {
      throw StateError('Document $documentId does not exist');
    }

    final quality = await readJpegQualityFromDb(_db);
    final root = await _libraryRoot();
    final stagingDir = Directory(p.join(root.path, '.tmp_${_nextStem()}'));
    await stagingDir.create(recursive: true);

    final staged = <_StagedPage>[];
    final movedPaths = <String>[];

    try {
      for (final draft in drafts) {
        staged.add(await _renderIntoStaging(draft, stagingDir, quality));
      }

      final targetDir = await _docDir(documentId);
      await targetDir.create(recursive: true);

      await _db.transaction(() async {
        final maxPosRow = await _db.customSelect(
          'SELECT COALESCE(MAX(position), -1) AS max_pos FROM pages WHERE document_id = ?',
          variables: [Variable.withInt(documentId)],
          readsFrom: {_db.pages},
        ).getSingle();
        var nextPos = maxPosRow.read<int>('max_pos') + 1;

        for (final item in staged) {
          final finalSrc = p.join(targetDir.path, item.srcFileName);
          final finalPage = p.join(targetDir.path, item.pageFileName);
          final finalThumb = p.join(targetDir.path, item.thumbFileName);

          await _moveFile(item.stagedSrcPath, finalSrc);
          movedPaths.add(finalSrc);
          await _moveFile(item.stagedPagePath, finalPage);
          movedPaths.add(finalPage);
          await _moveFile(item.stagedThumbPath, finalThumb);
          movedPaths.add(finalThumb);

          await _db.into(_db.pages).insert(
                PagesCompanion.insert(
                  documentId: documentId,
                  position: nextPos,
                  sourcePath: finalSrc,
                  pagePath: finalPage,
                  thumbPath: finalThumb,
                  width: item.width,
                  height: item.height,
                  quad: encodeQuad(item.draft.quad),
                  cropPaper: Value(item.draft.paper.name),
                  sheetOptions: Value(_encodeSheet(item.draft)),
                  rotation: _rotationToDegrees(item.draft.rotation),
                  filter: item.draft.filter.name,
                  brightness: item.draft.brightness,
                  contrast: item.draft.contrast,
                ),
              );
          nextPos += 1;
        }

        await (_db.update(_db.documents)
              ..where((t) => t.id.equals(documentId)))
            .write(DocumentsCompanion(updatedAt: Value(DateTime.now())));
      });

      await _safeDeleteDir(stagingDir);
    } catch (_) {
      for (final filePath in movedPaths) {
        await _safeDeleteFile(filePath);
      }
      await _safeDeleteDir(stagingDir);
      rethrow;
    }
  }

  @override
  Future<void> updatePage(int pageId, PageDraft draft) =>
      _updatePage(pageId, draft);

  @override
  Future<void> updatePageForVersion(
    int pageId,
    int imageVersion,
    PageDraft draft,
  ) => _updatePage(pageId, draft, expectedVersion: imageVersion);

  Future<void> _updatePage(
    int pageId,
    PageDraft draft, {
    int? expectedVersion,
  }) async {
    final pageQuery = _db.select(_db.pages)..where((t) => t.id.equals(pageId));
    final existing = await pageQuery.getSingleOrNull();
    // A replaced source may already have been deleted. Reject before rendering.
    if (expectedVersion != null && existing?.imageVersion != expectedVersion) {
      throw PageVersionConflict(pageId);
    }
    if (existing == null) {
      throw StateError('Page $pageId does not exist');
    }
    final baseVersion = expectedVersion ?? existing.imageVersion;

    final quality = await readJpegQualityFromDb(_db);
    final root = await _libraryRoot();
    final stagingDir = Directory(p.join(root.path, '.tmp_${_nextStem()}'));
    await stagingDir.create(recursive: true);

    final sourceChanged =
        p.normalize(draft.sourcePath) != p.normalize(existing.sourcePath);
    final movedPaths = <String>[];

    try {
      final stem = _nextStem();
      final inputPath = sourceChanged ? draft.sourcePath : existing.sourcePath;
      String? stagedSrcPath;
      if (sourceChanged) {
        stagedSrcPath = p.join(stagingDir.path, '${stem}_src.jpg');
        if (await File(inputPath).exists()) {
          await File(inputPath).copy(stagedSrcPath);
        }
      }

      final stagedPagePath = p.join(stagingDir.path, '${stem}_page.jpg');
      final stagedThumbPath = p.join(stagingDir.path, '${stem}_thumb.jpg');

      final info = await _engine.renderPage(
        inputPath: (stagedSrcPath != null && await File(stagedSrcPath).exists())
            ? stagedSrcPath
            : inputPath,
        recipe: draft.toRecipe(maxLongEdge: maxPageLongEdge),
        outputPath: stagedPagePath,
        jpegQuality: quality,
        thumbnailPath: stagedThumbPath,
        thumbnailLongEdge: pageThumbnailLongEdge,
      );

      if (stagedSrcPath != null && !await File(stagedSrcPath).exists()) {
        if (await File(stagedPagePath).exists()) {
          await File(stagedPagePath).copy(stagedSrcPath);
        }
      }

      final targetDir = await _docDir(existing.documentId);
      await targetDir.create(recursive: true);

      final finalSrc = sourceChanged
          ? p.join(targetDir.path, '${stem}_src.jpg')
          : existing.sourcePath;
      final finalPage = p.join(targetDir.path, '${stem}_page.jpg');
      final finalThumb = p.join(targetDir.path, '${stem}_thumb.jpg');

      if (sourceChanged && stagedSrcPath != null) {
        await _moveFile(stagedSrcPath, finalSrc);
        movedPaths.add(finalSrc);
      }
      await _moveFile(stagedPagePath, finalPage);
      movedPaths.add(finalPage);
      await _moveFile(stagedThumbPath, finalThumb);
      movedPaths.add(finalThumb);

      await _db.transaction(() async {
        // A concurrent edit may have superseded both the recipe and its files.
        final update = _db.update(_db.pages)
          ..where((t) =>
              t.id.equals(pageId) & t.imageVersion.equals(baseVersion));
        final changed = await update.write(
          PagesCompanion(
            imageVersion: Value(baseVersion + 1),
            sourcePath: Value(finalSrc),
            pagePath: Value(finalPage),
            thumbPath: Value(finalThumb),
            width: Value(info.width),
            height: Value(info.height),
            quad: Value(encodeQuad(draft.quad)),
            cropPaper: Value(draft.paper.name),
            sheetOptions: Value(_encodeSheet(draft)),
            rotation: Value(_rotationToDegrees(draft.rotation)),
            filter: Value(draft.filter.name),
            brightness: Value(draft.brightness),
            contrast: Value(draft.contrast),
            ocrText: const Value(null),
            ocrLines: const Value(null),
            ocrAt: const Value(null),
            ocrImageVersion: const Value(null),
          ),
        );
        if (changed == 0) throw PageVersionConflict(pageId);

        await (_db.update(_db.documents)
              ..where((t) => t.id.equals(existing.documentId)))
            .write(DocumentsCompanion(updatedAt: Value(DateTime.now())));
      });

      await _safeDeleteDir(stagingDir);

      // Remove superseded files after commit succeeds.
      await _safeDeleteFile(existing.pagePath);
      await _safeDeleteFile(existing.thumbPath);
      if (sourceChanged) {
        await _safeDeleteFile(existing.sourcePath);
      }
    } catch (error) {
      for (final filePath in movedPaths) {
        await _safeDeleteFile(filePath);
      }
      await _safeDeleteDir(stagingDir);
      // Another writer can retire the input before the renderer opens it.
      if (expectedVersion != null && error is! PageVersionConflict) {
        final current = await pageQuery.getSingleOrNull();
        if (current?.imageVersion != expectedVersion) {
          throw PageVersionConflict(pageId);
        }
      }
      rethrow;
    }
  }

  @override
  Future<void> reorderPages(int documentId, List<int> pageIdsInOrder) async {
    final order = List<int>.of(pageIdsInOrder, growable: false);
    await _db.transaction(() async {
      final query = _db.selectOnly(_db.pages)
        ..addColumns([_db.pages.id])
        ..where(_db.pages.documentId.equals(documentId));
      final currentIds = await query.map((row) => row.read(_db.pages.id)!).get();
      if (order.length != currentIds.length ||
          !order.toSet().containsAll(currentIds)) {
        throw StateError('Page order must contain each current page exactly once');
      }
      for (var i = 0; i < order.length; i++) {
        await (_db.update(_db.pages)
              ..where(
                (t) =>
                    t.id.equals(order[i]) &
                    t.documentId.equals(documentId),
              ))
            .write(PagesCompanion(position: Value(i)));
      }
      await (_db.update(_db.documents)..where((t) => t.id.equals(documentId)))
          .write(DocumentsCompanion(updatedAt: Value(DateTime.now())));
    });
  }

  @override
  Future<void> deletePages(List<int> pageIds) async {
    if (pageIds.isEmpty) return;

    final rows = await (_db.select(_db.pages)
          ..where((t) => t.id.isIn(pageIds)))
        .get();
    if (rows.isEmpty) return;

    final affectedDocIds = rows.map((r) => r.documentId).toSet();

    await _db.transaction(() async {
      await (_db.delete(_db.pages)..where((t) => t.id.isIn(pageIds))).go();
      final now = DateTime.now();
      for (final docId in affectedDocIds) {
        final remaining = await (_db.select(_db.pages)
              ..where((t) => t.documentId.equals(docId))
              ..orderBy([
                (t) => OrderingTerm.asc(t.position),
                (t) => OrderingTerm.asc(t.id),
              ]))
            .get();
        for (var i = 0; i < remaining.length; i++) {
          if (remaining[i].position != i) {
            await (_db.update(_db.pages)
                  ..where((t) => t.id.equals(remaining[i].id)))
                .write(PagesCompanion(position: Value(i)));
          }
        }
        await (_db.update(_db.documents)..where((t) => t.id.equals(docId)))
            .write(DocumentsCompanion(updatedAt: Value(now)));
      }
    });

    for (final row in rows) {
      await _safeDeleteFile(row.sourcePath);
      await _safeDeleteFile(row.pagePath);
      await _safeDeleteFile(row.thumbPath);
    }
  }

  @override
  Future<void> renameDocument(int id, String title) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return;
    await (_db.update(_db.documents)..where((t) => t.id.equals(id))).write(
      DocumentsCompanion(
        title: Value(trimmed),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  @override
  Future<void> deleteDocuments(List<int> ids) async {
    if (ids.isEmpty) return;

    await _db.transaction(() async {
      await (_db.delete(_db.pages)..where((t) => t.documentId.isIn(ids))).go();
      await (_db.delete(_db.documents)..where((t) => t.id.isIn(ids))).go();
    });

    for (final id in ids) {
      final dir = await _docDir(id);
      await _safeDeleteDir(dir);
    }
  }

  @override
  Future<void> moveToFolder(List<int> documentIds, int? folderId) async {
    if (documentIds.isEmpty) return;
    await (_db.update(_db.documents)..where((t) => t.id.isIn(documentIds)))
        .write(
      DocumentsCompanion(
        folderId: Value(folderId),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  @override
  Future<void> saveOcr(int pageId, List<OcrLine> lines) async {
    await saveOcrForVersion(pageId, 1, lines);
  }

  @override
  Future<bool> saveOcrForVersion(
    int pageId,
    int imageVersion,
    List<OcrLine> lines,
  ) async {
    final now = DateTime.now();
    final joined = lines.map((line) => line.text).join('\n');
    final encoded = encodeOcrLines(lines);

    return _db.transaction(() async {
      final update = _db.update(_db.pages)
        ..where((t) => t.id.equals(pageId) & t.imageVersion.equals(imageVersion));
      final updated = await update.writeReturning(
        PagesCompanion(
          ocrImageVersion: Value(imageVersion),
          ocrText: Value(joined),
          ocrLines: Value(encoded),
          ocrAt: Value(now),
        ),
      );
      if (updated.isEmpty) return false;
      await (_db.update(_db.documents)
            ..where((t) => t.id.equals(updated.single.documentId)))
          .write(DocumentsCompanion(updatedAt: Value(now)));
      return true;
    });
  }

  @override
  Stream<List<Folder>> watchFolders() {
    return (_db.select(_db.folders)
          ..orderBy([
            (t) => OrderingTerm.asc(t.name),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .watch()
        .map(
          (rows) => rows
              .map(
                (r) => Folder(
                  id: r.id,
                  name: r.name,
                  createdAt: r.createdAt,
                ),
              )
              .toList(),
        );
  }

  @override
  Future<int> createFolder(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Folder name cannot be empty');
    }
    return _db.into(_db.folders).insert(
          FoldersCompanion.insert(
            name: trimmed,
            createdAt: DateTime.now(),
          ),
        );
  }

  @override
  Future<void> renameFolder(int id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await (_db.update(_db.folders)..where((t) => t.id.equals(id)))
        .write(FoldersCompanion(name: Value(trimmed)));
  }

  @override
  Future<void> deleteFolder(int id) async {
    await _db.transaction(() async {
      await (_db.update(_db.documents)..where((t) => t.folderId.equals(id)))
          .write(const DocumentsCompanion(folderId: Value(null)));
      await (_db.delete(_db.folders)..where((t) => t.id.equals(id))).go();
    });
  }

  @override
  Future<int> storageBytes() async {
    final root = await _libraryRoot();
    return _directoryBytesSync(root);
  }

  Future<_StagedPage> _renderIntoStaging(
    PageDraft draft,
    Directory stagingDir,
    int quality,
  ) async {
    final stem = _nextStem();
    final srcFileName = '${stem}_src.jpg';
    final pageFileName = '${stem}_page.jpg';
    final thumbFileName = '${stem}_thumb.jpg';

    final stagedSrcPath = p.join(stagingDir.path, srcFileName);
    final stagedPagePath = p.join(stagingDir.path, pageFileName);
    final stagedThumbPath = p.join(stagingDir.path, thumbFileName);

    final sourceFile = File(draft.sourcePath);
    if (await sourceFile.exists()) {
      await sourceFile.copy(stagedSrcPath);
    }

    final renderInput =
        await File(stagedSrcPath).exists() ? stagedSrcPath : draft.sourcePath;

    final info = await _engine.renderPage(
      inputPath: renderInput,
      recipe: draft.toRecipe(maxLongEdge: maxPageLongEdge),
      outputPath: stagedPagePath,
      jpegQuality: quality,
      thumbnailPath: stagedThumbPath,
      thumbnailLongEdge: pageThumbnailLongEdge,
    );

    if (!await File(stagedSrcPath).exists() &&
        await File(stagedPagePath).exists()) {
      await File(stagedPagePath).copy(stagedSrcPath);
    }

    return _StagedPage(
      draft: draft,
      srcFileName: srcFileName,
      pageFileName: pageFileName,
      thumbFileName: thumbFileName,
      stagedSrcPath: stagedSrcPath,
      stagedPagePath: stagedPagePath,
      stagedThumbPath: stagedThumbPath,
      width: info.width,
      height: info.height,
    );
  }

  DocumentDetail? _mapDetailRows(List<QueryRow> rows) {
    if (rows.isEmpty) return null;
    final first = rows.first;
    final docId = first.read<int>('d_id');
    final pages = <DocPage>[];

    for (final row in rows) {
      final pageId = row.readNullable<int>('p_id');
      if (pageId == null) continue;
      final sourcePath = row.read<String>('p_source_path');
      final rawSheet = row.readNullable<String>('p_sheet_options');
      final sheetJson = rawSheet == null
          ? null
          : jsonDecode(rawSheet) as Map<String, Object?>;
      final quad = decodeQuad(row.read<String>('p_quad'));
      final rotation = _degreesToRotation(row.read<int>('p_rotation'));
      final filter = _parseFilter(row.read<String>('p_filter'));
      final brightness = row.read<double>('p_brightness');
      final contrast = row.read<double>('p_contrast');
      final ocrLinesRaw = row.readNullable<String>('p_ocr_lines');

      pages.add(
        DocPage(
          id: pageId,
          documentId: docId,
          position: row.read<int>('p_position'),
          sourcePath: sourcePath,
          pagePath: row.read<String>('p_page_path'),
          imageVersion: row.read<int>('p_image_version'),
          ocrImageVersion: row.readNullable<int>('p_ocr_image_version'),
          thumbPath: row.read<String>('p_thumb_path'),
          width: row.read<int>('p_width'),
          height: row.read<int>('p_height'),
          draft: PageDraft(
            sourcePath: sourcePath,
            quad: quad,
            paper: CropPaper.values.asNameMap()[row.readNullable<String>('p_crop_paper')] ??
                CropPaper.auto,
            sheetOptions: sheetJson == null ? null : parseCardSheet(sheetJson),
            sheetCardCount: sheetJson?['card_count'] as int? ?? 1,
            rotation: rotation,
            filter: filter,
            brightness: brightness,
            contrast: contrast,
          ),
          ocrText: row.readNullable<String>('p_ocr_text'),
          ocrLines: ocrLinesRaw == null ? null : decodeOcrLines(ocrLinesRaw),
        ),
      );
    }

    return DocumentDetail(
      id: docId,
      title: first.read<String>('d_title'),
      folderId: first.readNullable<int>('d_folder_id'),
      createdAt: first.read<DateTime>('d_created_at'),
      updatedAt: first.read<DateTime>('d_updated_at'),
      pages: pages,
    );
  }

  static String? _encodeSheet(PageDraft draft) {
    final options = draft.sheetOptions;
    if (options == null) return null;
    return jsonEncode({...cardSheetJson(options), 'card_count': draft.sheetCardCount});
  }

  static String _defaultTitle(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  static String _escapeLike(String input) => input
      .replaceAll('\\', '\\\\')
      .replaceAll('%', '\\%')
      .replaceAll('_', '\\_');

  static Future<void> _moveFile(String from, String to) async {
    final file = File(from);
    if (!await file.exists()) return;
    try {
      await file.rename(to);
    } on FileSystemException {
      await file.copy(to);
      await file.delete();
    }
  }

  static Future<void> _safeDeleteFile(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } on FileSystemException {
      // Best-effort cleanup.
    }
  }

  static Future<void> _safeDeleteDir(Directory dir) async {
    try {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } on FileSystemException {
      // Best-effort cleanup.
    }
  }

  static int _directoryBytesSync(Directory dir) {
    if (!dir.existsSync()) return 0;
    var total = 0;
    try {
      for (final entity in dir.listSync(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            total += entity.lengthSync();
          } on FileSystemException {
            // Ignore concurrently removed files.
          }
        }
      }
    } on FileSystemException {
      // Ignore concurrently removed directory.
    }
    return total;
  }
}

class _StagedPage {
  const _StagedPage({
    required this.draft,
    required this.srcFileName,
    required this.pageFileName,
    required this.thumbFileName,
    required this.stagedSrcPath,
    required this.stagedPagePath,
    required this.stagedThumbPath,
    required this.width,
    required this.height,
  });

  final PageDraft draft;
  final String srcFileName;
  final String pageFileName;
  final String thumbFileName;
  final String stagedSrcPath;
  final String stagedPagePath;
  final String stagedThumbPath;
  final int width;
  final int height;
}

/// Encodes a [ScanQuad] as a JSON array of 8 numbers.
String encodeQuad(ScanQuad q) => jsonEncode([
      q.tl.x,
      q.tl.y,
      q.tr.x,
      q.tr.y,
      q.br.x,
      q.br.y,
      q.bl.x,
      q.bl.y,
    ]);

/// Decodes a [ScanQuad] from a JSON array of 8 numbers.
ScanQuad decodeQuad(String raw) {
  final list = (jsonDecode(raw) as List<dynamic>)
      .map((e) => (e as num).toDouble())
      .toList();
  if (list.length != 8) return fullQuad;
  return ScanQuad(
    tl: ScanPoint(x: list[0], y: list[1]),
    tr: ScanPoint(x: list[2], y: list[3]),
    br: ScanPoint(x: list[4], y: list[5]),
    bl: ScanPoint(x: list[6], y: list[7]),
  );
}

/// Serialises OCR lines to JSON for storage in `pages.ocr_lines`.
String encodeOcrLines(List<OcrLine> lines) => jsonEncode(
      lines
          .map(
            (l) => {
              'text': l.text,
              'confidence': l.confidence,
              'quad': [
                l.quad.tl.x,
                l.quad.tl.y,
                l.quad.tr.x,
                l.quad.tr.y,
                l.quad.br.x,
                l.quad.br.y,
                l.quad.bl.x,
                l.quad.bl.y,
              ],
            },
          )
          .toList(),
    );

/// Deserialises OCR lines from `pages.ocr_lines` JSON.
List<OcrLine> decodeOcrLines(String raw) {
  final list = jsonDecode(raw) as List<dynamic>;
  return list.map((entry) {
    final map = entry as Map<String, dynamic>;
    final coords = (map['quad'] as List<dynamic>)
        .map((e) => (e as num).toDouble())
        .toList();
    final quad = coords.length == 8
        ? ScanQuad(
            tl: ScanPoint(x: coords[0], y: coords[1]),
            tr: ScanPoint(x: coords[2], y: coords[3]),
            br: ScanPoint(x: coords[4], y: coords[5]),
            bl: ScanPoint(x: coords[6], y: coords[7]),
          )
        : fullQuad;
    return OcrLine(
      text: map['text'] as String? ?? '',
      quad: quad,
      confidence: (map['confidence'] as num?)?.toDouble() ?? 0,
    );
  }).toList();
}

int _rotationToDegrees(ScanRotation rotation) => switch (rotation) {
      ScanRotation.deg0 => 0,
      ScanRotation.deg90 => 90,
      ScanRotation.deg180 => 180,
      ScanRotation.deg270 => 270,
    };

ScanRotation _degreesToRotation(int degrees) => switch (degrees % 360) {
      90 => ScanRotation.deg90,
      180 => ScanRotation.deg180,
      270 => ScanRotation.deg270,
      _ => ScanRotation.deg0,
    };

ScanFilter _parseFilter(String raw) {
  for (final filter in ScanFilter.values) {
    if (filter.name == raw) return filter;
  }
  return ScanFilter.enhance;
}
