# Spec: app shell, storage, library, document, settings, tools

Your paths: `app/lib/main.dart`, `app/lib/app/**`, `app/lib/data/**`,
`app/lib/features/library/**`, `app/lib/features/document/**`,
`app/lib/features/settings/**`, `app/lib/features/tools/**`,
`app/lib/l10n/parts/{shell,library,document,settings,tools}_{zh,en,ja}.arb`,
`app/test/**` except `app/test/capture/**`, and `app/pubspec.yaml` (you own it;
report every dependency you add, with licence and publish date).

Already there, use as is: `lib/engine/*` (`ScanEngine`, `scanEngineProvider`,
`PageDraft`, `FakeScanEngine`), `lib/ui/tokens.dart`, `lib/ui/theme.dart`,
`lib/l10n/parts/common_*.arb`, and three entry points owned by other agents
that you only call: `features/capture/scan_flow.dart` (`cameraCaptureSupported`,
`startCameraFlow`, `startImportFlow`, `editPageFlow`),
`features/export/export_entry.dart` (`showExportSheet`),
`features/ocr/ocr_entry.dart` (`openOcrText`).

The Figma file (same tokens and components as `lib/ui`) defines the look:
warm paper background, white surfaces, indigo accent, Lucide icons, 10 px
radius on controls and 16 px on cards.

## Storage (`lib/data`)

Drift database `scanworkshop.sqlite` in the application support directory;
files of a document in `<support>/library/doc_<id>/`. Tables:

- `folders(id, name, created_at)`
- `documents(id, title, folder_id null, created_at, updated_at)`
- `pages(id, document_id, position, source_path, page_path, thumb_path,
  width, height, quad (8 numbers), rotation, filter, brightness, contrast,
  image_version, ocr_image_version null, ocr_text null, ocr_lines null (JSON),
  ocr_at null)`
- `settings(key, value)`

Public API other features code against (keep these names and shapes):

```dart
final documentRepositoryProvider = Provider<DocumentRepository>(...);

class DocumentSummary { int id; String title; int? folderId; DateTime updatedAt;
  int pageCount; String? coverThumbPath; int sizeBytes; }
class DocPage { int id; int documentId; int position; String sourcePath; String pagePath;
  String thumbPath; int width; int height; PageDraft draft; String? ocrText;
  List<OcrLine>? ocrLines; int imageVersion; int? ocrImageVersion; }
class DocumentDetail { int id; String title; int? folderId; DateTime createdAt;
  DateTime updatedAt; List<DocPage> pages; }
enum DocumentSort { updatedDesc, createdDesc, titleAsc }

abstract interface class DocumentRepository {
  Stream<List<DocumentSummary>> watchDocuments({int? folderId, String query, DocumentSort sort});
  Stream<DocumentDetail?> watchDocument(int id);
  Future<DocumentDetail?> getDocument(int id);
  /// Renders every draft (page + thumbnail) and stores the document. Title defaults to a dated name.
  Future<int> createDocument({String? title, required List<PageDraft> drafts, int? folderId});
  Future<void> addPages(int documentId, List<PageDraft> drafts);
  /// Re-renders the page, increments its image version and clears its OCR.
  Future<void> updatePage(int pageId, PageDraft draft);
  /// Rejects an order that does not contain every current page exactly once.
  Future<void> reorderPages(int documentId, List<int> pageIdsInOrder);
  Future<void> deletePages(List<int> pageIds);
  Future<void> renameDocument(int id, String title);
  Future<void> deleteDocuments(List<int> ids);
  Future<void> moveToFolder(List<int> documentIds, int? folderId);
  /// Compatibility entry point for the initial rendering (image version 1).
  Future<void> saveOcr(int pageId, List<OcrLine> lines);
  /// Returns false if the recognised page has been edited or deleted.
  Future<bool> saveOcrForVersion(int pageId, int imageVersion, List<OcrLine> lines);
  Stream<List<Folder>> watchFolders();
  Future<int> createFolder(String name);
  Future<void> renameFolder(int id, String name);
  Future<void> deleteFolder(int id);   // documents move to "all documents"
  Future<int> storageBytes();
}
```

Search matches the title and the current image's recognised text (`LIKE`,
case-insensitive). Upgrading a v1 database clears its unverifiable OCR cache
and preserves the pages and edit recipes. Version 3 adds nullable
`crop_paper` and `sheet_options` to pages. Existing rows default to automatic
crop proportions and ordinary export sizing. A physical sheet stores the
original card, paper, gap and nominal DPI before storage resampling.
Rendering writes the source copy, the page (JPEG quality from settings, long
edge capped at 3000 px) and a 400 px thumbnail through `ScanEngine.renderPage`;
a failed render leaves no half-written rows or files. Deleting removes files.

Settings (`settingsProvider`, a `Notifier` over the `settings` table): language
(system / zh / en / ja), theme (system / light / dark), default filter, page
JPEG quality (high 92 / standard 85 / small 70), default PDF page size,
recognise text automatically after scanning (default on).

Android cloud backup and device transfer include only
`<support>/preferences.json`, with the seven typed user preferences. A new
installation restores them into the settings table. The document library,
staged images, SQLite database and journal files stay on the device.

## Shell (`lib/app`)

`MaterialApp.router` with go_router, theme and locale from settings. Routes:
`/` library, `/folder/:id`, `/doc/:id`, `/doc/:id/page/:pageId`, `/tools`,
`/settings`. Width below 600: bottom bar with Documents and Tools and the
raised round Scan button between them; settings behind a gear icon in the
library top bar. From 600: left sidebar (app name, primary "New scan" button,
All documents, folders, Tools, Settings at the bottom). The Scan button opens a
menu: Scan with camera (only when `cameraCaptureSupported`), Import images,
Import PDF. Result drafts go to `createDocument`, then the new document opens.

## Library

List and grid view (toggle, remembered), sort menu, search field, folder
chips / sidebar folders, empty state that explains the three ways to add a
document, long-press or checkbox multi-select with move / delete (with
confirmation), document row: cover thumbnail, title, "3 pages · today 14:32 ·
1.2 MB", overflow menu (rename, move, export, delete). Desktop drag-and-drop
import (`desktop_drop`) was removed in v0.1.0 because it depended on the
MPL-2.0 `dbus` package; desktop imports use the file dialog instead. A small
"processed on this device only" pill sits under the search field.

Import images: `file_selector` (multiple) -> `ScanEngine.importImage` into the
temp directory -> `startImportFlow` -> `createDocument`. Import PDF: render
each page with `pdfrx` at about 200 dpi (long edge at most 2400 px), store as
image pages with the whole-image quad and the Original filter. Show progress
and allow cancel for long imports; report a failed file by name.

## Document

Below 1024: page grid (reorder by drag, multi-select delete), add pages, tap a
page for a zoomable full-screen viewer with rotate / edit (`editPageFlow` ->
`updatePage`) / delete. From 1024: three panes — page rail (200 px), zoomable
page, inspector (280 px: size, filter, rotate, edit, recognised text preview,
Recognise text and Export buttons). Top bar: editable title, Export
(`showExportSheet`), Text (`openOcrText`), overflow.

## Settings and Tools

Settings: the options above; a Privacy section stating in plain words that
scanning, recognition and export run on the device, there is no account, no
ads and no usage data collection; storage used; open-source licences
(`showLicensePage`); version. Tools: tiles for Import images, Import PDF and
Merge PDFs (pick several, `ScanEngine.pdfMerge`, save with `file_selector`).
Only list tools that work.

## Tests

Repository tests with an in-memory database, a temp directory and
`FakeScanEngine` (create, add, update, reorder, delete, search, folders, failed
render cleanup); settings persistence; widget tests for the empty and filled
library and for the shell at 390 px and 1280 px wide.
