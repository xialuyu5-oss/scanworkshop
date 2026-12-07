//! Flutter-facing API of the scan core.
//!
//! Images travel as file paths, never as pixel buffers (except small previews
//! and camera luma frames). Every quad that crosses the bridge is normalised:
//! `x` and `y` are fractions of the image width and height, so the same quad
//! is valid for the original photo and for any downscaled copy of it.

use std::path::Path;
use std::sync::{Arc, RwLock};

use anyhow::{anyhow, bail, Context, Result};
use flutter_rust_bridge::frb;
use scan_imaging as imaging;
use scan_ocr::{OcrEngine, OcrOptions};
use scan_types::{Point, Quad, TextLine};

#[frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct ScanPoint {
    pub x: f32,
    pub y: f32,
}

/// Corners as they appear on screen, each coordinate in `0.0..=1.0`.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct ScanQuad {
    pub tl: ScanPoint,
    pub tr: ScanPoint,
    pub br: ScanPoint,
    pub bl: ScanPoint,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct ScanDetection {
    pub quad: ScanQuad,
    pub confidence: f32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ImageInfo {
    pub width: u32,
    pub height: u32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ScanFilter {
    Original,
    Enhance,
    Lighten,
    Grayscale,
    BlackWhite,
}

/// Clockwise quarter turns.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ScanRotation {
    Deg0,
    Deg90,
    Deg180,
    Deg270,
}

/// Everything needed to turn a source photo into a finished page.
#[derive(Debug, Clone)]
pub struct PageRecipe {
    /// `None` keeps the whole image.
    pub quad: Option<ScanQuad>,
    pub rotation: ScanRotation,
    pub filter: ScanFilter,
    /// -1.0..=1.0
    pub brightness: f32,
    /// -1.0..=1.0
    pub contrast: f32,
    /// 0.0..=1.0
    pub sharpen: f32,
    pub max_long_edge: Option<u32>,
    /// Width divided by height in source-corner order, before rotation.
    pub aspect_ratio: Option<f64>,
}

#[derive(Debug, Clone)]
pub struct OcrLine {
    pub text: String,
    pub quad: ScanQuad,
    pub confidence: f32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PdfPageSize {
    FitImage,
    A3,
    A4,
    A5,
    B5,
    Letter,
    Legal,
}

#[derive(Debug, Clone)]
pub struct PdfPageSpec {
    /// A finished page image (JPEG or PNG).
    pub image_path: String,
    /// Text layer; empty for an image-only page.
    pub lines: Vec<OcrLine>,
    /// Store as 1-bit black/white (use for pages rendered with `BlackWhite`).
    pub bilevel: bool,
    /// Physical paper size for a composed sheet, in final reading orientation.
    pub sheet: Option<SheetSize>,
    /// Centred bounds of the cards, used to reject paper that would clip them.
    pub content: Option<SheetSize>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ExportImageFormat {
    Jpg,
    Png,
}

#[derive(Debug, Clone)]
pub struct PdfExportOptions {
    pub page_size: PdfPageSize,
    pub margin_pt: f32,
    pub title: Option<String>,
    pub author: Option<String>,
    /// PDF date body such as `20261205213000+08'00'`.
    pub creation_date: Option<String>,
    /// Optional long-edge pixel cap applied to each page before embedding.
    /// `None` keeps stored page dimensions.
    pub max_long_edge: Option<u32>,
    /// Optional JPEG quality (1..=100) for re-encoding non-bilevel pages.
    /// When both `max_long_edge` and `jpeg_quality` are `None`, stored JPEGs
    /// are embedded without re-encoding.
    pub jpeg_quality: Option<u8>,
}

// ---- images ---------------------------------------------------------------

/// Decodes any supported image, applies its EXIF orientation and stores it as
/// the JPEG the rest of the pipeline works from.
pub fn import_image(
    input_path: String,
    output_path: String,
    max_long_edge: Option<u32>,
    jpeg_quality: u8,
) -> Result<ImageInfo> {
    let image = imaging::load_image(Path::new(&input_path))
        .with_context(|| format!("cannot read {input_path}"))?;
    let image = match max_long_edge {
        Some(cap) if cap > 0 => imaging::resize_to_fit(&image, cap),
        _ => image,
    };
    imaging::save_jpeg(&image, Path::new(&output_path), jpeg_quality)?;
    Ok(info(&image))
}

/// Finds the page outline in a stored image.
pub fn detect_document(image_path: String) -> Result<Option<ScanDetection>> {
    let image = imaging::load_image(Path::new(&image_path))?;
    let found = imaging::detect_document(&image, &imaging::DetectOptions::default());
    Ok(found.map(|d| ScanDetection {
        quad: normalise(&d.quad, image.width(), image.height()),
        confidence: d.confidence,
    }))
}

/// Finds the page outline in a camera preview frame (8-bit luma plane).
pub fn detect_document_luma(
    luma: Vec<u8>,
    width: u32,
    height: u32,
    row_stride: u32,
) -> Option<ScanDetection> {
    imaging::detect_document_luma(
        &luma,
        width,
        height,
        row_stride,
        &imaging::DetectOptions::default(),
    )
    .map(|d| ScanDetection {
        quad: normalise(&d.quad, width, height),
        confidence: d.confidence,
    })
}

/// Renders the finished page to `output_path` (JPEG) and optionally a thumbnail.
pub fn render_page(
    input_path: String,
    recipe: PageRecipe,
    output_path: String,
    jpeg_quality: u8,
    thumbnail_path: Option<String>,
    thumbnail_long_edge: u32,
) -> Result<ImageInfo> {
    let source = imaging::load_image(Path::new(&input_path))?;
    let page = imaging::process_page_with_aspect(
        &source,
        &core_recipe(&recipe, &source),
        recipe.aspect_ratio,
    )?;
    imaging::save_jpeg(&page, Path::new(&output_path), jpeg_quality)?;
    if let Some(thumbnail_path) = thumbnail_path {
        let thumbnail = imaging::resize_to_fit(&page, thumbnail_long_edge.max(16));
        imaging::save_jpeg(&thumbnail, Path::new(&thumbnail_path), 80)?;
    }
    Ok(info(&page))
}

/// Renders a small JPEG for interactive previews. Call it on a downscaled copy
/// of the photo so it stays fast.
pub fn render_preview(
    input_path: String,
    recipe: PageRecipe,
    max_long_edge: u32,
) -> Result<Vec<u8>> {
    let source = imaging::load_image(Path::new(&input_path))?;
    let aspect = recipe.aspect_ratio;
    let mut recipe = core_recipe(&recipe, &source);
    recipe.max_long_edge = Some(max_long_edge.max(16));
    let page = imaging::process_page_with_aspect(&source, &recipe, aspect)?;
    Ok(imaging::encode_jpeg(&page, 85)?)
}

/// Physical sheet dimensions in millimetres.
#[derive(Debug, Clone, Copy)]
pub struct SheetSize {
    pub width_mm: f64,
    pub height_mm: f64,
}

/// Standard or explicitly measured card format.
#[derive(Debug, Clone, Copy)]
pub enum CardType {
    Id1,
    Id3,
    Custom,
}

/// Physical parameters used to compose a card sheet.
#[derive(Debug, Clone, Copy)]
pub struct CardSheetOptions {
    pub card_type: CardType,
    pub custom_size: Option<SheetSize>,
    pub sheet: SheetSize,
    pub gap_mm: f32,
    pub dpi: u32,
}


/// Exports one stored page image as JPG or lossless PNG, optionally capping its
/// long edge and re-encoding JPEG at `jpeg_quality` (1..=100).
pub fn export_page_image(
    input_path: String,
    output_path: String,
    format: ExportImageFormat,
    max_long_edge: Option<u32>,
    jpeg_quality: u8,
) -> Result<ImageInfo> {
    if max_long_edge == Some(0) {
        bail!("max_long_edge must be positive");
    }
    let image = imaging::load_image(Path::new(&input_path))
        .with_context(|| format!("cannot read {input_path}"))?;
    let image = match max_long_edge {
        Some(cap) => imaging::resize_to_fit(&image, cap),
        None => image,
    };
    match format {
        ExportImageFormat::Jpg => {
            imaging::save_jpeg(&image, Path::new(&output_path), jpeg_quality)?;
        }
        ExportImageFormat::Png => {
            imaging::save_png(&image, Path::new(&output_path))?;
        }
    }
    Ok(info(&image))
}


// ---- OCR --------------------------------------------------------------------

static OCR: RwLock<Option<Arc<OcrEngine>>> = RwLock::new(None);

/// Loads the recognition models once. `models_dir` contains
/// `det/inference.onnx`, `rec/inference.onnx` and `rec/inference.yml`.
pub fn ocr_load(models_dir: String) -> Result<()> {
    if ocr_is_loaded() {
        return Ok(());
    }
    let engine = OcrEngine::from_dir(Path::new(&models_dir))?;
    *OCR.write().map_err(|_| anyhow!("OCR state is poisoned"))? = Some(Arc::new(engine));
    Ok(())
}

#[frb(sync)]
pub fn ocr_is_loaded() -> bool {
    OCR.read().map(|engine| engine.is_some()).unwrap_or(false)
}

/// Recognises the text lines of a finished page image, in reading order.
pub fn ocr_recognize(image_path: String) -> Result<Vec<OcrLine>> {
    let engine = OCR
        .read()
        .map_err(|_| anyhow!("OCR state is poisoned"))?
        .clone()
        .ok_or_else(|| anyhow!("OCR models are not loaded"))?;
    let image = imaging::load_image(Path::new(&image_path))?;
    let lines = engine.recognize(&image, &OcrOptions::default())?;
    Ok(lines
        .into_iter()
        .map(|line| OcrLine {
            quad: normalise(&line.quad, image.width(), image.height()),
            text: line.text,
            confidence: line.confidence,
        })
        .collect())
}

// ---- PDF --------------------------------------------------------------------

/// Writes the pages to one PDF. Pages with `lines` get an invisible text layer.
pub fn export_pdf(
    pages: Vec<PdfPageSpec>,
    options: PdfExportOptions,
    output_path: String,
) -> Result<()> {
    if pages.is_empty() {
        bail!("nothing to export");
    }
    if options.max_long_edge == Some(0) {
        bail!("max_long_edge must be positive");
    }
    if let Some(quality) = options.jpeg_quality {
        if !(1..=100).contains(&quality) {
            bail!("jpeg_quality must be in 1..=100");
        }
    }
    let pdf_options = scan_pdf::PdfOptions {
        page_size: match options.page_size {
            PdfPageSize::FitImage => scan_pdf::PageSize::FitImage,
            PdfPageSize::A3 => scan_pdf::PageSize::A3,
            PdfPageSize::A4 => scan_pdf::PageSize::A4,
            PdfPageSize::A5 => scan_pdf::PageSize::A5,
            PdfPageSize::B5 => scan_pdf::PageSize::B5,
            PdfPageSize::Letter => scan_pdf::PageSize::Letter,
            PdfPageSize::Legal => scan_pdf::PageSize::Legal,
        },
        margin_pt: options.margin_pt,
        title: options.title,
        author: options.author,
        creation_date: options.creation_date,
        ..scan_pdf::PdfOptions::default()
    };
    let pages = pages
        .into_iter()
        .map(|spec| prepare_pdf_page(spec, options.max_long_edge, options.jpeg_quality));
    scan_pdf::write_pdf_streaming(pages, &pdf_options, Path::new(&output_path))
}

fn prepare_pdf_page(
    spec: PdfPageSpec,
    max_long_edge: Option<u32>,
    jpeg_quality: Option<u8>,
) -> Result<(scan_pdf::PdfPage, Option<scan_pdf::PhysicalSheet>)> {
    let path = Path::new(&spec.image_path);
    let bytes = std::fs::read(path).with_context(|| format!("cannot read {}", path.display()))?;
    let (width, height, image) = if !spec.bilevel
        && max_long_edge.is_none()
        && jpeg_quality.is_none()
        && image::guess_format(&bytes).ok() == Some(image::ImageFormat::Jpeg)
    {
        let (w, h) =
            image::ImageReader::with_format(std::io::Cursor::new(&bytes), image::ImageFormat::Jpeg)
                .into_dimensions()
                .with_context(|| format!("invalid JPEG {}", path.display()))?;
        (w, h, scan_pdf::PageImage::Jpeg(bytes))
    } else {
        let resized = {
            let loaded = imaging::decode_image(&bytes)
                .with_context(|| format!("cannot decode {}", path.display()))?;
            drop(bytes);
            match max_long_edge {
                Some(cap) if loaded.width().max(loaded.height()) > cap => {
                    imaging::resize_to_fit(&loaded, cap)
                }
                _ => loaded,
            }
        };
        let (w, h) = resized.dimensions();
        let image = if spec.bilevel {
            use image::Pixel;
            // Overwrite consumed RGB triples with one black/white sample each.
            let mut data = resized.into_raw();
            let pixels = data.len() / 3;
            for i in 0..pixels {
                let rgb = image::Rgb([data[3 * i], data[3 * i + 1], data[3 * i + 2]]);
                data[i] = if rgb.to_luma()[0] < 128 { 0 } else { 255 };
            }
            data.truncate(pixels);
            scan_pdf::PageImage::Bilevel {
                width: w,
                height: h,
                data,
            }
        } else if jpeg_quality.is_some() || max_long_edge.is_some() {
            scan_pdf::PageImage::Jpeg(imaging::encode_jpeg(&resized, jpeg_quality.unwrap_or(85))?)
        } else {
            scan_pdf::PageImage::Rgb8 {
                width: w,
                height: h,
                data: resized.into_raw(),
            }
        };
        (w, h, image)
    };
    let mut text: Vec<TextLine> = spec
        .lines
        .into_iter()
        .map(|line| TextLine {
            text: line.text,
            quad: to_pixels(&line.quad, width, height),
            confidence: line.confidence,
        })
        .collect();
    scan_ocr::sort_reading_order(&mut text);
    let sheet = spec.sheet.map(|s| {
        let content = spec.content.unwrap_or(s);
        scan_pdf::PhysicalSheet {
            paper_mm: (s.width_mm, s.height_mm),
            content_mm: (content.width_mm, content.height_mm),
        }
    });
    Ok((
        scan_pdf::PdfPage {
            image,
            text,
            dpi: None,
        },
        sheet,
    ))
}

pub fn pdf_page_count(pdf_path: String) -> Result<u32> {
    Ok(scan_pdf::page_count(&std::fs::read(pdf_path)?)? as u32)
}




// ---- conversions --------------------------------------------------------------

fn info(image: &imaging::RgbImage) -> ImageInfo {
    ImageInfo {
        width: image.width(),
        height: image.height(),
    }
}

fn normalise(quad: &Quad, width: u32, height: u32) -> ScanQuad {
    let (w, h) = (width.max(1) as f32, height.max(1) as f32);
    let p = |p: Point| ScanPoint {
        x: p.x / w,
        y: p.y / h,
    };
    ScanQuad {
        tl: p(quad.tl),
        tr: p(quad.tr),
        br: p(quad.br),
        bl: p(quad.bl),
    }
}

fn to_pixels(quad: &ScanQuad, width: u32, height: u32) -> Quad {
    let (w, h) = (width as f32, height as f32);
    let p = |p: ScanPoint| Point::new(p.x * w, p.y * h);
    Quad::new(p(quad.tl), p(quad.tr), p(quad.br), p(quad.bl))
}

fn core_recipe(recipe: &PageRecipe, source: &imaging::RgbImage) -> imaging::PageRecipe {
    imaging::PageRecipe {
        quad: recipe
            .quad
            .as_ref()
            .map(|q| to_pixels(q, source.width(), source.height())),
        rotation: match recipe.rotation {
            ScanRotation::Deg0 => imaging::Rotation::Deg0,
            ScanRotation::Deg90 => imaging::Rotation::Deg90,
            ScanRotation::Deg180 => imaging::Rotation::Deg180,
            ScanRotation::Deg270 => imaging::Rotation::Deg270,
        },
        enhance: imaging::EnhanceOptions {
            filter: match recipe.filter {
                ScanFilter::Original => imaging::Filter::Original,
                ScanFilter::Enhance => imaging::Filter::Enhance,
                ScanFilter::Lighten => imaging::Filter::Lighten,
                ScanFilter::Grayscale => imaging::Filter::Grayscale,
                ScanFilter::BlackWhite => imaging::Filter::BlackWhite,
            },
            brightness: recipe.brightness,
            contrast: recipe.contrast,
            sharpen: recipe.sharpen,
        },
        max_long_edge: recipe.max_long_edge,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::{DynamicImage, ImageFormat, Rgb, RgbImage};
    use std::fs;
    use std::path::PathBuf;
    use std::sync::atomic::{AtomicU64, Ordering};

    static COUNTER: AtomicU64 = AtomicU64::new(0);

    fn temp_dir(name: &str) -> PathBuf {
        let id = COUNTER.fetch_add(1, Ordering::Relaxed);
        let dir =
            std::env::temp_dir().join(format!("sw_bridge_test_{name}_{}_{id}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    fn textured_page(width: u32, height: u32) -> RgbImage {
        RgbImage::from_fn(width, height, |x, y| {
            let line = if y % 28 < 4 && (x % 19) < 12 { 30 } else { 240 };
            let r = (line as u32 + ((x * 7 + y * 3) % 15)) as u8;
            let g = (line as u32 + ((x * 5 + y * 11) % 15)) as u8;
            let b = (line as u32 + ((x * 13 + y * 2) % 15)) as u8;
            Rgb([r, g, b])
        })
    }

    fn pdf_xobject_dimensions(pdf_path: &Path) -> Vec<(i64, i64)> {
        let doc = lopdf::Document::load(pdf_path).unwrap();
        let mut dims = Vec::new();
        for object in doc.objects.values() {
            if let lopdf::Object::Stream(stream) = object {
                let is_image = stream
                    .dict
                    .get(b"Subtype")
                    .ok()
                    .and_then(|v| v.as_name().ok())
                    == Some(b"Image".as_slice());
                if is_image {
                    let w = stream.dict.get(b"Width").unwrap().as_i64().unwrap();
                    let h = stream.dict.get(b"Height").unwrap().as_i64().unwrap();
                    dims.push((w, h));
                }
            }
        }
        dims
    }

    #[test]
    fn import_image_accepts_all_supported_formats_and_rejects_heic() {
        let dir = temp_dir("formats");
        let sample = textured_page(48, 32);

        let formats = [
            ("sample.jpg", ImageFormat::Jpeg),
            ("sample.png", ImageFormat::Png),
            ("sample.webp", ImageFormat::WebP),
            ("sample.bmp", ImageFormat::Bmp),
            ("sample.tiff", ImageFormat::Tiff),
            ("sample.gif", ImageFormat::Gif),
        ];

        for (name, format) in formats {
            let in_path = dir.join(name);
            let out_path = dir.join(format!("{name}.out.jpg"));
            let mut buf = std::io::Cursor::new(Vec::new());
            DynamicImage::ImageRgb8(sample.clone())
                .write_to(&mut buf, format)
                .unwrap();
            fs::write(&in_path, buf.into_inner()).unwrap();

            let info = import_image(
                in_path.to_string_lossy().into_owned(),
                out_path.to_string_lossy().into_owned(),
                None,
                92,
            )
            .unwrap_or_else(|e| panic!("failed to import {name}: {e}"));
            assert_eq!((info.width, info.height), (48, 32), "format {name}");
            let reloaded = imaging::load_image(&out_path).unwrap();
            assert_eq!(reloaded.dimensions(), (48, 32));
        }

        // HEIC bytes fail cleanly rather than succeeding or panicking.
        let heic_path = dir.join("iphone.heic");
        fs::write(
            &heic_path,
            b"\x00\x00\x00\x18ftypheic\x00\x00\x00\x00mif1heic",
        )
        .unwrap();
        let heic_out = dir.join("iphone.out.jpg");
        assert!(import_image(
            heic_path.to_string_lossy().into_owned(),
            heic_out.to_string_lossy().into_owned(),
            None,
            92,
        )
        .is_err());

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn export_pdf_orders_ocr_text_layer_in_reading_order() {
        let dir = temp_dir("pdf_reading_order");
        let src_path = dir.join("page.jpg");
        imaging::save_jpeg(&textured_page(1000, 1400), &src_path, 90).unwrap();
        let out_path = dir.join("ordered.pdf");

        let mk_line = |text: &str, x0: f32, y0: f32, x1: f32, y1: f32| OcrLine {
            text: text.to_string(),
            quad: ScanQuad {
                tl: ScanPoint { x: x0, y: y0 },
                tr: ScanPoint { x: x1, y: y0 },
                br: ScanPoint { x: x1, y: y1 },
                bl: ScanPoint { x: x0, y: y1 },
            },
            confidence: 0.99,
        };

        // Page 0: two-column article given in scrambled detection order.
        let two_col = vec![
            mk_line("Right line 2", 0.54, 0.14, 0.94, 0.16),
            mk_line("Left line 2", 0.06, 0.14, 0.46, 0.16),
            mk_line("Right line 1", 0.54, 0.10, 0.94, 0.12),
            mk_line("Left line 1", 0.06, 0.10, 0.46, 0.12),
        ];
        // Page 1: vertical Japanese given in scrambled order.
        let vert_jp = vec![
            mk_line("三列目左", 0.62, 0.10, 0.66, 0.60),
            mk_line("一列目右", 0.78, 0.10, 0.82, 0.60),
            mk_line("二列目中", 0.70, 0.10, 0.74, 0.60),
        ];

        let img_str = src_path.to_string_lossy().into_owned();
        export_pdf(
            vec![
                PdfPageSpec {
                    image_path: img_str.clone(),
                    lines: two_col,
                    bilevel: false,
                    sheet: None,
                    content: None,
                },
                PdfPageSpec {
                    image_path: img_str,
                    lines: vert_jp,
                    bilevel: false,
                    sheet: None,
                    content: None,
                },
            ],
            PdfExportOptions {
                page_size: PdfPageSize::FitImage,
                margin_pt: 0.0,
                title: None,
                author: None,
                creation_date: None,
                max_long_edge: None,
                jpeg_quality: None,
            },
            out_path.to_string_lossy().into_owned(),
        )
        .unwrap();

        let pdf_bytes = fs::read(&out_path).unwrap();
        let extracted = pdf_extract::extract_text_from_mem(&pdf_bytes).expect("extract text");
        let order_of = |needle: &str| extracted.find(needle).expect(needle);
        let mut positions: Vec<usize> = [
            "Left line 1",
            "Left line 2",
            "Right line 1",
            "Right line 2",
            "一列目右",
            "二列目中",
            "三列目左",
        ]
        .iter()
        .map(|needle| order_of(needle))
        .collect();
        let dedup = positions.clone();
        positions.dedup();
        assert_eq!(positions, dedup, "expected strings overlap in extraction");
        let mut sorted = positions.clone();
        sorted.sort();
        assert_eq!(positions, sorted, "text layer is not in reading order");

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn export_pdf_streams_mixed_pages_and_preserves_output_on_late_error() {
        let dir = temp_dir("pdf_stream");
        let src = dir.join("threshold.png");
        let img = RgbImage::from_fn(9, 5, |x, _| Rgb([127 + (x % 2) as u8; 3]));
        imaging::save_png(&img, &src).unwrap();
        let jpg = dir.join("photo.jpg");
        imaging::save_jpeg(&img, &jpg, 90).unwrap();
        let dest = dir.join("mixed.pdf");
        let page = |path: &Path, bilevel, text: &str| PdfPageSpec {
            image_path: path.to_string_lossy().into_owned(),
            lines: vec![OcrLine {
                text: text.into(),
                quad: ScanQuad {
                    tl: ScanPoint { x: 0.0, y: 0.0 },
                    tr: ScanPoint { x: 1.0, y: 0.0 },
                    br: ScanPoint { x: 1.0, y: 0.5 },
                    bl: ScanPoint { x: 0.0, y: 0.5 },
                },
                confidence: 1.0,
            }],
            bilevel,
            sheet: None,
            content: None,
        };
        let options = PdfExportOptions {
            page_size: PdfPageSize::FitImage,
            margin_pt: 0.0,
            title: None,
            author: None,
            creation_date: None,
            max_long_edge: None,
            jpeg_quality: None,
        };
        let expected = ["黑白𠮷", "原色Ａ！", "写真𠮷😀"];
        let mut pages = vec![
            page(&src, true, expected[0]),
            page(&src, false, expected[1]),
            page(&jpg, false, expected[2]),
        ];
        pages[0].sheet = Some(SheetSize {
            width_mm: 50.8,
            height_mm: 25.4,
        });
        let export =
            |pages| export_pdf(pages, options.clone(), dest.to_string_lossy().into_owned());
        fs::write(&dest, b"existing file").unwrap();
        export(pages).unwrap();
        let bytes = fs::read(&dest).unwrap();
        let doc = lopdf::Document::load_mem(&bytes).unwrap();
        assert_eq!(doc.get_pages().len(), 3);
        for ((num, id), text) in doc.get_pages().into_iter().zip(expected) {
            let page = doc.get_dictionary(id).unwrap();
            let media = page.get(b"MediaBox").unwrap().as_array().unwrap();
            let dims = (media[2].as_float().unwrap(), media[3].as_float().unwrap());
            assert_eq!(dims, if num == 1 { (144.0, 72.0) } else { (3.24, 1.8) });
            assert_eq!(
                doc.extract_text(&[num]).unwrap().trim_end_matches('\n'),
                text
            );
            let images = doc.get_page_images(id).unwrap();
            let image = &images[0];
            assert_eq!((image.width, image.height), (9, 5));
            match num {
                1 => {
                    assert_eq!(image.bits_per_component, Some(1));
                    let stream = doc.get_object(image.id).unwrap().as_stream().unwrap();
                    assert_eq!(stream.decompressed_content().unwrap(), [0x55, 0].repeat(5));
                }
                2 => {
                    let stream = doc.get_object(image.id).unwrap().as_stream().unwrap();
                    assert_eq!(stream.decompressed_content().unwrap(), *img.as_raw());
                }
                _ => assert_eq!(image.content, fs::read(&jpg).unwrap()),
            }
        }
        let err = export(vec![
            page(&src, true, ""),
            page(&dir.join("missing"), false, ""),
        ])
        .unwrap_err();
        assert!(err.to_string().contains("missing"));
        assert_eq!(fs::read(&dest).unwrap(), bytes);
        assert_eq!(fs::read_dir(&dir).unwrap().count(), 3);
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn export_pdf_compression_presets_decrease_size_and_cap_pixels() {
        let dir = temp_dir("pdf_presets");
        let src_path = dir.join("page.jpg");
        let img = textured_page(1800, 2400);
        imaging::save_jpeg(&img, &src_path, 95).unwrap();

        let make_pdf = |name: &str, max_long_edge: Option<u32>, jpeg_quality: Option<u8>| {
            let out_path = dir.join(name);
            export_pdf(
                vec![PdfPageSpec {
                    image_path: src_path.to_string_lossy().into_owned(),
                    lines: vec![OcrLine {
                        text: "Invoice 2026".into(),
                        quad: ScanQuad {
                            tl: ScanPoint { x: 0.1, y: 0.1 },
                            tr: ScanPoint { x: 0.5, y: 0.1 },
                            br: ScanPoint { x: 0.5, y: 0.15 },
                            bl: ScanPoint { x: 0.1, y: 0.15 },
                        },
                        confidence: 0.99,
                    }],
                    bilevel: false,
                    sheet: None,
                    content: None,
                }],
                PdfExportOptions {
                    page_size: PdfPageSize::A4,
                    margin_pt: 0.0,
                    title: Some("Slim Test".into()),
                    author: None,
                    creation_date: None,
                    max_long_edge,
                    jpeg_quality,
                },
                out_path.to_string_lossy().into_owned(),
            )
            .unwrap();
            let bytes = fs::metadata(&out_path).unwrap().len();
            let dims = pdf_xobject_dimensions(&out_path);
            (bytes, dims)
        };

        let (orig_size, orig_dims) = make_pdf("orig.pdf", None, None);
        let (bal_size, bal_dims) = make_pdf("balanced.pdf", Some(2000), Some(82));
        let (cmp_size, cmp_dims) = make_pdf("compact.pdf", Some(1200), Some(68));

        assert_eq!(orig_dims, vec![(1800, 2400)]);
        assert_eq!(bal_dims, vec![(1500, 2000)]);
        assert_eq!(cmp_dims, vec![(900, 1200)]);
        assert!(
            orig_size > bal_size && bal_size > cmp_size,
            "expected orig ({orig_size}) > balanced ({bal_size}) > compact ({cmp_size})"
        );

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn export_page_image_jpg_and_png_respect_presets() {
        let dir = temp_dir("image_presets");
        let src_path = dir.join("page.jpg");
        let img = textured_page(1800, 2400);
        imaging::save_jpeg(&img, &src_path, 95).unwrap();

        for (format, ext) in [
            (ExportImageFormat::Jpg, "jpg"),
            (ExportImageFormat::Png, "png"),
        ] {
            let run = |tag: &str, max_edge: Option<u32>, quality: u8| {
                let out = dir.join(format!("{tag}.{ext}"));
                let info = export_page_image(
                    src_path.to_string_lossy().into_owned(),
                    out.to_string_lossy().into_owned(),
                    format,
                    max_edge,
                    quality,
                )
                .unwrap();
                let len = fs::metadata(&out).unwrap().len();
                let decoded = imaging::load_image(&out).unwrap();
                assert_eq!(decoded.dimensions(), (info.width, info.height));
                (len, info)
            };

            let (orig_len, orig_info) = run("orig", None, 95);
            let (bal_len, bal_info) = run("bal", Some(2000), 82);
            let (cmp_len, cmp_info) = run("cmp", Some(1200), 68);

            assert_eq!((orig_info.width, orig_info.height), (1800, 2400));
            assert_eq!((bal_info.width, bal_info.height), (1500, 2000));
            assert_eq!((cmp_info.width, cmp_info.height), (900, 1200));
            assert!(
                orig_len > bal_len && bal_len > cmp_len,
                "{ext}: expected orig ({orig_len}) > bal ({bal_len}) > cmp ({cmp_len})"
            );
        }

        let _ = fs::remove_dir_all(&dir);
    }


}
