# Spec: text recognition, export and the card sheet tool

Your paths: `app/lib/features/ocr/**`, `app/lib/features/export/**`,
`app/lib/features/cards/**`, `app/lib/l10n/parts/{ocr,export,cards}_{zh,en,ja}.arb`,
`app/test/{ocr,export,cards}/**`. You may also add tiles to the tools screen
and add single call sites where a document is created (to start automatic
recognition); list every such edit in your report. Do not edit `pubspec.yaml`.

Use as is: `lib/engine/*` (`ScanEngine` incl. `loadOcr`, `recognize`,
`exportPdf`, `composeCardSheet`), `lib/data/*` (`DocumentRepository`,
`DocumentDetail`, `DocPage`, settings), `lib/features/capture/scan_flow.dart`.
Keep the signatures in `export_entry.dart` and `ocr_entry.dart`.

## Recognition (`features/ocr`)

- `OcrService` (Riverpod provider). On first use it copies the bundled models
  (`assets/models/ppocrv5/det/inference.onnx`, `rec/inference.onnx`,
  `rec/inference.yml`) from the asset bundle to
  `<application support>/models/ppocrv5/` (skip files already there with the
  right size), then calls `ScanEngine.loadOcr` once. If the assets are missing
  (a build without models) it reports that as a typed error; the UI then says
  that this build has no recognition models instead of crashing.
- `recognizeDocument(documentId, {onProgress})` recognises every page that has
  no text yet (`ScanEngine.recognize(page.pagePath)`), one page at a time, and
  stores results with `DocumentRepository.saveOcrForVersion` using the image
  version captured with the path. Results for replaced images are discarded.
  Cancellable.
- After a document is created or pages are added, and the setting "recognise
  text automatically" is on, recognition starts in the background.
- `openOcrText`: screen with page chips, the text of the selected page
  (selectable), Copy page, Copy all, Export as TXT, Recognise again; progress
  while running; an empty state when a page has no text.

## Export (`features/export`)

`showExportSheet`: bottom sheet on phones, dialog from 600 px. Format: PDF,
JPG images, TXT. For PDF: "include text layer (searchable)" switch — on by
default; if pages lack text, recognition runs first with progress — page size
(fit image, A4, Letter, A3, A5, B5, Legal) and file name. Build with
`ScanEngine.exportPdf` (`PdfPageSpec(imagePath: page.pagePath, lines: ...,
bilevel: filter is black & white)`, title = document title, creation date
now). Actions: Share (`share_plus`) and Save to file (`file_selector` save
dialog on desktop; on phones Share covers it). Exports are written to the temp
directory first. Show the page count and resulting size; no watermark, ever.

Searchable PDF and TXT use OCR matching each page's image version. If an
in-flight recognition job is superseded, that page can export without text.
If pages change while either file is being written, discard it before sharing.

## Card sheet (`features/cards`)

Select a card template, take or pick one or two sides, and adjust each crop
(`startCameraFlow` / `startImportFlow`). Render with the Original or Enhance
filter and pass the template parameters to `ScanEngine.composeCardSheet`.
Store the sheet with its physical layout. In mixed PDFs each intact sheet
keeps its scale on the selected paper, while FitImage uses its saved paper
dimensions. Ordinary pages retain the usual scale-to-fit behaviour. See
[the card template format](core-cards.md).

## Tests

`OcrService` with `FakeScanEngine` and a fake asset bundle (copy once, load
once, missing assets -> typed error, progress, cancel); export options map to
the right `exportPdf` arguments (text layer on/off, bilevel, page size); widget
tests for the sheet and the text screen.
