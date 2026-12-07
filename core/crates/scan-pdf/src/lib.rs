//! Pure-Rust PDF 1.7 writer (image and searchable OCR PDFs) for ScanWorkshop.
//! Page-level manipulation of existing PDFs lives in `scan-pdf-tools`.

mod font;
mod jpeg;
mod tools;
mod writer;

pub use scan_types::{Point, Quad, TextLine};

/// Error returned by PDF writing and page manipulation operations.
#[derive(Debug, thiserror::Error)]
pub enum PdfError {
    #[error("invalid input: {0}")]
    InvalidInput(String),
    #[error("unsupported image: {0}")]
    UnsupportedImage(String),
    #[error("cannot parse PDF: {0}")]
    Parse(String),
    #[error(transparent)]
    Io(#[from] std::io::Error),
}

/// Convenience result alias using [`PdfError`].
pub type Result<T> = std::result::Result<T, PdfError>;

// ---- writer ----------------------------------------------------------------

/// Target sheet size for generated PDF pages.
#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub enum PageSize {
    /// Page takes the size of the image at the page's DPI (no margins).
    #[default]
    FitImage,
    /// ISO A3 (842 × 1191 pt).
    A3,
    /// ISO A4 (595 × 842 pt).
    A4,
    /// ISO A5 (420 × 595 pt).
    A5,
    /// JIS B5 (516 × 729 pt).
    B5,
    /// US Letter (612 × 792 pt).
    Letter,
    /// US Legal (612 × 1008 pt).
    Legal,
    /// Custom sheet size in PDF points (1 pt = 1/72 inch).
    Custom { width_pt: f32, height_pt: f32 },
}

/// Sheet orientation applied to fixed or custom page sizes.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Orientation {
    /// Automatically matches each page's image aspect ratio.
    #[default]
    Auto,
    /// Forces portrait orientation (width ≤ height).
    Portrait,
    /// Forces landscape orientation (width ≥ height).
    Landscape,
}

/// Configuration for building or writing a PDF document.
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
    /// Written to `/Creator` and `/Producer`. Default `"ScanWorkshop"`.
    pub creator: String,
    /// PDF date string body, e.g. `"20261205213000+08'00'"`. `None` writes no
    /// dates, which makes the output byte-for-byte reproducible.
    pub creation_date: Option<String>,
}

impl Default for PdfOptions {
    fn default() -> Self {
        Self {
            page_size: PageSize::FitImage,
            orientation: Orientation::Auto,
            margin_pt: 0.0,
            default_dpi: 200.0,
            title: None,
            author: None,
            subject: None,
            keywords: None,
            creator: "ScanWorkshop".to_string(),
            creation_date: None,
        }
    }
}

/// Image payload for one PDF page.
#[derive(Debug, Clone)]
pub enum PageImage {
    /// A complete JPEG file, embedded as-is (`DCTDecode`, no re-encode).
    /// 8-bit greyscale or YCbCr/RGB, baseline or progressive. CMYK is rejected.
    Jpeg(Vec<u8>),
    /// Raw 8-bit RGB, `data.len() == width * height * 3`. Stored Flate-compressed.
    Rgb8 {
        width: u32,
        height: u32,
        data: Vec<u8>,
    },
    /// Raw 8-bit grey. Stored Flate-compressed.
    Gray8 {
        width: u32,
        height: u32,
        data: Vec<u8>,
    },
    /// Raw 8-bit grey that is known to contain only 0 and 255 (black/white
    /// scans). Stored as a 1-bit image, Flate-compressed; much smaller than JPEG.
    Bilevel {
        width: u32,
        height: u32,
        data: Vec<u8>,
    },
}

/// A single scanned page with its image, optional OCR text lines, and DPI.
#[derive(Debug, Clone)]
pub struct PdfPage {
    pub image: PageImage,
    /// OCR lines in pixel coordinates of `image`. Empty = image-only page.
    pub text: Vec<TextLine>,
    /// Resolution of the image; `None` uses [`PdfOptions::default_dpi`].
    pub dpi: Option<f32>,
}

/// Builds a PDF 1.7 document in memory from the given pages and options.
pub fn build_pdf(pages: &[PdfPage], options: &PdfOptions) -> Result<Vec<u8>> {
    writer::build_pdf(pages, options)
}

/// Writes an already loaded slice of pages to disk with the same bytes as
/// [`build_pdf`]. Use [`write_pdf_streaming`] to load source images on demand.
pub fn write_pdf(pages: &[PdfPage], options: &PdfOptions, path: &std::path::Path) -> Result<()> {
    writer::write_pdf(pages.iter().map(|p| Ok((p, None))), options, path)
}

/// Original paper and occupied bounds of a centred card layout, in reading orientation.
#[derive(Debug, Clone, Copy)]
pub struct PhysicalSheet {
    /// Physical dimensions represented by the entire page image.
    pub paper_mm: (f64, f64),
    /// Physical dimensions of the centred stack of cards.
    pub content_mm: (f64, f64),
}

/// Writes a mixed document. Saved sheets retain their scale on the requested paper.
/// FitImage restores the original paper. A fixed sheet too small for the cards is rejected.
pub fn write_pdf_with_sheet_sizes(
    pages: &[PdfPage],
    options: &PdfOptions,
    sizes_mm: &[Option<PhysicalSheet>],
    path: &std::path::Path,
) -> Result<()> {
    if sizes_mm.len() != pages.len() {
        return Err(PdfError::InvalidInput(
            "expected one sheet size per page".into(),
        ));
    }
    let pages = pages.iter().zip(sizes_mm.iter().copied()).map(Ok);
    writer::write_pdf(pages, options, path)
}

/// Writes each owned page and its optional sheet layout before requesting the next.
/// Loader and PDF errors preserve the destination. The completed file is staged
/// in the destination directory so replacement stays on the same filesystem.
pub fn write_pdf_streaming<E: From<PdfError>>(
    pages: impl IntoIterator<Item = std::result::Result<(PdfPage, Option<PhysicalSheet>), E>>,
    options: &PdfOptions,
    path: &std::path::Path,
) -> std::result::Result<(), E> {
    writer::write_pdf(pages.into_iter(), options, path)
}

// ---- tools on existing PDFs ------------------------------------------------

/// Returns the number of pages in an existing PDF document.
pub fn page_count(pdf: &[u8]) -> Result<usize> {
    tools::page_count(pdf)
}
