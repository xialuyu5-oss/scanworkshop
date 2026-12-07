import '../engine/page_draft.dart';
import '../engine/scan_engine.dart';

/// A user-created folder that groups documents in the library.
class Folder {
  const Folder({
    required this.id,
    required this.name,
    required this.createdAt,
  });

  final int id;
  final String name;
  final DateTime createdAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Folder &&
          id == other.id &&
          name == other.name &&
          createdAt == other.createdAt;

  @override
  int get hashCode => Object.hash(id, name, createdAt);
}

/// Summary of a stored document for list and grid views.
class DocumentSummary {
  const DocumentSummary({
    required this.id,
    required this.title,
    this.folderId,
    required this.updatedAt,
    required this.pageCount,
    this.coverThumbPath,
    required this.sizeBytes,
  });

  final int id;
  final String title;
  final int? folderId;
  final DateTime updatedAt;
  final int pageCount;
  final String? coverThumbPath;
  final int sizeBytes;
}

/// One stored page of a document, including its editable [draft] and OCR data.
class DocPage {
  const DocPage({
    required this.id,
    required this.documentId,
    required this.position,
    required this.sourcePath,
    required this.pagePath,
    this.imageVersion = 1,
    required this.thumbPath,
    required this.width,
    required this.height,
    required this.draft,
    this.ocrImageVersion,
    this._ocrText,
    this._ocrLines,
  });

  final int id;
  final int documentId;
  final int position;
  final String sourcePath;
  final String pagePath;
  final int imageVersion;
  final String thumbPath;
  final int width;
  final int height;
  final PageDraft draft;
  final int? ocrImageVersion;
  final String? _ocrText;
  final List<OcrLine>? _ocrLines;

  /// Only expose recognition results belonging to this rendered image.
  String? get ocrText => ocrImageVersion == imageVersion ? _ocrText : null;
  List<OcrLine>? get ocrLines =>
      ocrImageVersion == imageVersion ? _ocrLines : null;
}

/// Full document metadata together with its ordered pages.
class DocumentDetail {
  const DocumentDetail({
    required this.id,
    required this.title,
    this.folderId,
    required this.createdAt,
    required this.updatedAt,
    required this.pages,
  });

  final int id;
  final String title;
  final int? folderId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<DocPage> pages;
}

/// Sort orders supported when listing documents.
enum DocumentSort { updatedDesc, createdDesc, titleAsc }
