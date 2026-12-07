# Spec: `scan-pdf`

Writes scanned pages to PDF (optionally with an invisible, searchable text
layer) and does page-level edits on existing PDFs. Pure Rust, no C/C++
dependencies, must cross-compile to iOS and Android with plain `cargo build`.

Suggested dependencies (check versions and licences yourself): `pdf-writer`
(MIT OR Apache-2.0) or hand-written object serialisation for the writer,
`lopdf` (MIT) for the page tools, `miniz_oxide`/`flate2` (rust backend) for
Flate, `thiserror`. Dev-only: `lopdf`, `pdf-extract` or similar to read the
output back in tests.

## Public API (exact)

```rust
pub use scan_types::{Point, Quad, TextLine};

#[derive(Debug, thiserror::Error)]
pub enum PdfError {
    #[error("invalid input: {0}")]      InvalidInput(String),
    #[error("unsupported image: {0}")]  UnsupportedImage(String),
    #[error("cannot parse PDF: {0}")]   Parse(String),
    #[error(transparent)]               Io(#[from] std::io::Error),
}
pub type Result<T> = std::result::Result<T, PdfError>;

// ---- writer ---------------------------------------------------------------
#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub enum PageSize {
    /// Page takes the size of the image at the page's DPI (no margins).
    #[default] FitImage,
    A3, A4, A5, B5, Letter, Legal,
    Custom { width_pt: f32, height_pt: f32 },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Orientation { #[default] Auto, Portrait, Landscape }   // Auto follows the image

#[derive(Debug, Clone)]
pub struct PdfOptions {
    pub page_size: PageSize,
    pub orientation: Orientation,
    /// Margin around the image for fixed page sizes, in points. Default 0.
    pub margin_pt: f32,
    /// DPI assumed for `FitImage` when the page has none. Default 200.
    pub default_dpi: f32,
    pub title: Option<String>,
    pub author: Option<String>,
    pub subject: Option<String>,
    pub keywords: Option<String>,
    /// Written to /Creator and /Producer. Default "ScanWorkshop".
    pub creator: String,
    /// PDF date string body, e.g. "20261205213000+08'00'". `None` writes no
    /// dates, which makes the output byte-for-byte reproducible.
    pub creation_date: Option<String>,
}
impl Default for PdfOptions { .. }

#[derive(Debug, Clone)]
pub enum PageImage {
    /// A complete JPEG file, embedded as-is (DCTDecode, no re-encode).
    /// 8-bit greyscale or YCbCr/RGB, baseline or progressive. CMYK is rejected.
    Jpeg(Vec<u8>),
    /// Raw 8-bit RGB, `data.len() == width * height * 3`. Stored Flate-compressed.
    Rgb8 { width: u32, height: u32, data: Vec<u8> },
    /// Raw 8-bit grey. Stored Flate-compressed.
    Gray8 { width: u32, height: u32, data: Vec<u8> },
    /// Raw 8-bit grey that is known to contain only 0 and 255 (black/white
    /// scans). Stored as a 1-bit image, Flate-compressed; much smaller than JPEG.
    Bilevel { width: u32, height: u32, data: Vec<u8> },
}

#[derive(Debug, Clone)]
pub struct PdfPage {
    pub image: PageImage,
    /// OCR lines in pixel coordinates of `image`. Empty = image-only page.
    pub text: Vec<TextLine>,
    /// Resolution of the image; `None` uses `PdfOptions::default_dpi`.
    pub dpi: Option<f32>,
}

pub fn build_pdf(pages: &[PdfPage], options: &PdfOptions) -> Result<Vec<u8>>;
/// Same, written to `path` without holding the whole file in memory twice.
pub fn write_pdf(pages: &[PdfPage], options: &PdfOptions, path: &std::path::Path) -> Result<()>;

// ---- tools on existing PDFs -------------------------------------------------
pub fn page_count(pdf: &[u8]) -> Result<usize>;
/// Concatenates documents in order.
pub fn merge(pdfs: &[&[u8]]) -> Result<Vec<u8>>;
/// New document made of the given 0-based pages in the given order. Covers
/// split, delete, reorder and duplicate.
pub fn select_pages(pdf: &[u8], pages: &[usize]) -> Result<Vec<u8>>;
/// Adds `degrees` (multiple of 90, may be negative) to the /Rotate of the given 0-based pages.
pub fn rotate_pages(pdf: &[u8], pages: &[usize], degrees: i32) -> Result<Vec<u8>>;
```

## Behaviour requirements

Writer:

- Output is PDF 1.7, one image XObject per page, drawn to fill the page (minus
  margins) while keeping the aspect ratio, centred. `FitImage` page size in
  points is `pixels * 72 / dpi`. Fixed sizes: A3 842x1191, A4 595x842,
  A5 420x595, B5 (JIS) 516x729, Letter 612x792, Legal 612x1008; `Auto`
  orientation rotates the sheet to match the image.
- For pages with an explicit physical card layout, `write_pdf_with_sheet_sizes`
  restores the saved sheet dimensions under FitImage. On fixed paper it centres
  the sheet at the same scale and rejects paper too small for the card bounds.
  OCR and image placement share the same transform.
- JPEG is embedded untouched. Parse the SOF marker for size and component
  count; reject CMYK/4-component and broken files with `UnsupportedImage`.
- Text layer: invisible text (text render mode 3) drawn over the image so the
  PDF is searchable and text can be selected and copied in Acrobat, Chrome/Edge
  (PDFium), Preview and pdf.js. Text is arbitrary Unicode (Chinese, Japanese,
  Latin, anything). The robust technique is the one Tesseract uses: one Type0
  font with `Identity-H` encoding, a tiny embedded "glyphless" TrueType font as
  `CIDFontType2` (every CID maps to one empty glyph of fixed width), and a
  `ToUnicode` CMap in which each CID stands for one Unicode scalar value,
  assigned in first-appearance order, so no real font and no system CJK font is
  needed. Generate the font bytes in code (or embed a small constant you
  generated yourself) — do not copy font files from other projects. Characters
  outside the BMP get a single CID whose `bfchar` target is the full UTF-16
  surrogate pair; never split one scalar into two CIDs of lone surrogates.
- Each `TextLine` becomes one text run placed on the line's baseline
  (`quad.bl -> quad.br`), rotated to follow it, font size from the line height
  (`|tl - bl|`), horizontally scaled (`Tz`) so the run spans exactly the line
  width. Vertical text and RTL are out of scope.
- Deterministic: same input, same bytes (when `creation_date` is `None`).
- 500 pages of 2 MB JPEGs must not need more than about 2x the input in memory
  for `write_pdf` (stream page objects to the file; keep only the xref table).

Tools:

- `merge` / `select_pages` keep each page's content, resources (inherited
  attributes resolved), /MediaBox, /CropBox and /Rotate. Outlines, forms and
  annotations that point to removed pages may be dropped. Encrypted input
  returns `Parse` with a clear message.
- Out-of-range page indices return `InvalidInput`.

## Tests you must write

1. Structure: output parses with an independent reader (`lopdf`), has the right
   page count, MediaBox per page-size option and orientation, metadata fields.
2. JPEG pass-through: the exact JPEG bytes appear in the output; a CMYK JPEG
   and truncated JPEG are rejected.
3. Text layer round trip with an independent extractor: lines containing
   Chinese, Japanese kana, Latin with accents, digits, punctuation and one
   non-BMP character (for example U+20BB7) come back as the same strings in
   reading order. If the extractor crate cannot handle Identity-H/ToUnicode,
   decode the content stream and ToUnicode CMap yourself in the test, and say
   so in your report.
4. Geometry: for a known line quad, the text matrix written to the content
   stream places the run on the baseline (check numbers, including a rotated line).
5. Raw image variants (`Rgb8`, `Gray8`, `Bilevel`) decode back to the same pixels.
6. Reproducibility (two runs, identical bytes) and `write_pdf` == `build_pdf`.
7. Tools: merge counts, select order/duplicates, rotate values (including
   inherited /Rotate), error paths.

Also add `examples/make_pdf.rs`:
`cargo run --release --example make_pdf -- out.pdf page1.jpg [page2.jpg ...]`
writes a PDF with a sample text line on each page, for manual checks in real viewers.
