//! Streaming PDF 1.7 writer with pass-through JPEG, Flate-compressed raw
//! images, and an invisible searchable Unicode text layer.

use std::borrow::Borrow;
use std::collections::BTreeSet;
use std::fmt::Write as _;
use std::fs::{self, OpenOptions};
use std::io::{self, BufWriter, Write};
use std::path::Path;
use std::sync::atomic::{AtomicUsize, Ordering};

use flate2::write::ZlibEncoder;
use flate2::Compression;

use crate::font::{
    build_cid_to_gid_map, build_glyphless_ttf, build_tounicode_cmap, TextFonts, GLYPH_ADVANCE_WIDTH,
};
use crate::jpeg::{parse_jpeg, JpegColorSpace};
use crate::{
    Orientation, PageImage, PageSize, PdfError, PdfOptions, PdfPage, PhysicalSheet, Point, Result,
};

/// Builds a PDF 1.7 document in memory.
pub(crate) fn build_pdf(pages: &[PdfPage], options: &PdfOptions) -> Result<Vec<u8>> {
    let mut out = Vec::new();
    write_document(
        &mut out,
        pages.iter().map(|p| Result::Ok((p, None))),
        options,
    )?;
    Ok(out)
}

pub(crate) fn write_pdf<P: Borrow<PdfPage>, E: From<PdfError>>(
    pages: impl Iterator<Item = std::result::Result<(P, Option<PhysicalSheet>), E>>,
    options: &PdfOptions,
    path: &Path,
) -> std::result::Result<(), E> {
    // A later page may fail to decode or validate. Publish only a finished PDF,
    // including when the destination is also one of the caller's source files.
    static NEXT_FILE: AtomicUsize = AtomicUsize::new(0);
    let mut open = OpenOptions::new();
    open.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        open.mode(0o600);
    }
    let (staged, file) = loop {
        let n = NEXT_FILE.fetch_add(1, Ordering::Relaxed);
        let temp = path.with_file_name(format!(".scan-pdf-{}-{n}.tmp", std::process::id()));
        if temp == path {
            continue;
        }
        match open.open(&temp) {
            Ok(file) => break (temp, file),
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => continue,
            Err(e) => return Err(PdfError::Io(e).into()),
        }
    };
    let result = (|| {
        let mut writer = BufWriter::with_capacity(64 * 1024, file);
        write_document(&mut writer, pages, options)?;
        writer.flush().map_err(PdfError::Io)?;
        drop(writer);
        fs::rename(&staged, path).map_err(PdfError::Io)?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(staged);
    }
    result
}

struct ValidatedPage {
    img_w: u32,
    img_h: u32,
    jpeg_color_space: Option<JpegColorSpace>,
    page_w: f64,
    page_h: f64,
    draw_w: f64,
    draw_h: f64,
    offset_x: f64,
    offset_y: f64,
    scale: f64,
}

fn validate_options(options: &PdfOptions) -> Result<()> {
    if !options.default_dpi.is_finite() || options.default_dpi <= 0.0 {
        return Err(PdfError::InvalidInput(format!(
            "default_dpi must be finite and positive, got {}",
            options.default_dpi
        )));
    }
    if !options.margin_pt.is_finite() || options.margin_pt < 0.0 {
        return Err(PdfError::InvalidInput(format!(
            "margin_pt must be finite and non-negative, got {}",
            options.margin_pt
        )));
    }
    if let PageSize::Custom {
        width_pt,
        height_pt,
    } = options.page_size
    {
        if !width_pt.is_finite() || width_pt <= 0.0 || !height_pt.is_finite() || height_pt <= 0.0 {
            return Err(PdfError::InvalidInput(format!(
                "custom page dimensions must be finite and positive, got {width_pt}x{height_pt}"
            )));
        }
    }

    Ok(())
}

fn validate_page(
    idx: usize,
    page: &PdfPage,
    options: &PdfOptions,
    sheet: Option<PhysicalSheet>,
) -> Result<ValidatedPage> {
    if let Some(dpi) = page.dpi {
        if !dpi.is_finite() || dpi <= 0.0 {
            return Err(PdfError::InvalidInput(format!(
                "page {idx} dpi must be finite and positive, got {dpi}"
            )));
        }
    }

    let (img_w, img_h, jpeg_color_space) = match &page.image {
        PageImage::Jpeg(bytes) => {
            let info = parse_jpeg(bytes)?;
            (info.width, info.height, Some(info.color_space))
        }
        PageImage::Rgb8 {
            width,
            height,
            data,
        } => {
            validate_raw_image(idx, *width, *height, 3, data.len())?;
            (*width, *height, None)
        }
        PageImage::Gray8 {
            width,
            height,
            data,
        }
        | PageImage::Bilevel {
            width,
            height,
            data,
        } => {
            validate_raw_image(idx, *width, *height, 1, data.len())?;
            (*width, *height, None)
        }
    };

    let dpi = f64::from(page.dpi.unwrap_or(options.default_dpi));
    let paper = if let Some(sheet) = sheet {
        let (w, h) = sheet.paper_mm;
        let (cw, ch) = sheet.content_mm;
        if ![w, h, cw, ch].iter().all(|n| n.is_finite() && *n > 0.0)
            || cw > w + 0.01
            || ch > h + 0.01
        {
            return Err(PdfError::InvalidInput(
                "invalid physical sheet dimensions".into(),
            ));
        }
        let paper_pt = (w / 25.4 * 72.0, h / 25.4 * 72.0);
        if !paper_pt.0.is_finite() || !paper_pt.1.is_finite() {
            return Err(PdfError::InvalidInput(
                "physical sheet dimensions overflow".into(),
            ));
        }
        Some(paper_pt)
    } else {
        None
    };
    let (page_w, page_h) = match (options.page_size, paper) {
        (PageSize::FitImage, Some(original)) => original,
        _ => compute_page_size(options.page_size, options.orientation, img_w, img_h, dpi),
    };

    let margin = if matches!(options.page_size, PageSize::FitImage) {
        0.0
    } else {
        f64::from(options.margin_pt)
    };

    let avail_w = page_w - 2.0 * margin;
    let avail_h = page_h - 2.0 * margin;
    if avail_w <= 0.0 || avail_h <= 0.0 {
        return Err(PdfError::InvalidInput(format!(
            "margin {margin}pt exceeds page {idx} dimensions ({page_w}x{page_h}pt)"
        )));
    }

    if let Some(sheet) = sheet {
        // Fixed paper may trim blank margins, but never a card.
        if sheet.content_mm.0 > avail_w * 25.4 / 72.0 + 0.01
            || sheet.content_mm.1 > avail_h * 25.4 / 72.0 + 0.01
        {
            return Err(PdfError::InvalidInput(
                "cards do not fit the selected PDF paper at actual size".into(),
            ));
        }
    }
    let (draw_area_w, draw_area_h) = paper.unwrap_or((avail_w, avail_h));
    let scale = (draw_area_w / f64::from(img_w)).min(draw_area_h / f64::from(img_h));
    let draw_w = f64::from(img_w) * scale;
    let draw_h = f64::from(img_h) * scale;
    let offset_x = (page_w - draw_w) * 0.5;
    let offset_y = (page_h - draw_h) * 0.5;

    Ok(ValidatedPage {
        img_w,
        img_h,
        jpeg_color_space,
        page_w,
        page_h,
        draw_w,
        draw_h,
        offset_x,
        offset_y,
        scale,
    })
}

fn validate_raw_image(
    page_idx: usize,
    width: u32,
    height: u32,
    channels: usize,
    actual_len: usize,
) -> Result<()> {
    if width == 0 || height == 0 {
        return Err(PdfError::InvalidInput(format!(
            "page {page_idx} image dimensions must be non-zero, got {width}x{height}"
        )));
    }
    let expected = (width as usize)
        .checked_mul(height as usize)
        .and_then(|px| px.checked_mul(channels));
    if expected != Some(actual_len) {
        return Err(PdfError::InvalidInput(format!(
            "page {page_idx} image buffer length {actual_len} does not match {width}x{height}x{channels}"
        )));
    }
    Ok(())
}

fn compute_page_size(
    page_size: PageSize,
    orientation: Orientation,
    img_w: u32,
    img_h: u32,
    dpi: f64,
) -> (f64, f64) {
    match page_size {
        PageSize::FitImage => (f64::from(img_w) * 72.0 / dpi, f64::from(img_h) * 72.0 / dpi),
        PageSize::Custom {
            width_pt,
            height_pt,
        } => {
            let w = f64::from(width_pt);
            let h = f64::from(height_pt);
            match orientation {
                Orientation::Auto => {
                    if (img_w > img_h && w < h) || (img_h > img_w && w > h) {
                        (h, w)
                    } else {
                        (w, h)
                    }
                }
                Orientation::Portrait => (w.min(h), w.max(h)),
                Orientation::Landscape => (w.max(h), w.min(h)),
            }
        }
        named => {
            let (short, long) = match named {
                PageSize::A3 => (842.0, 1191.0),
                PageSize::A4 => (595.0, 842.0),
                PageSize::A5 => (420.0, 595.0),
                PageSize::B5 => (516.0, 729.0),
                PageSize::Letter => (612.0, 792.0),
                PageSize::Legal => (612.0, 1008.0),
                PageSize::FitImage | PageSize::Custom { .. } => unreachable!(),
            };
            match orientation {
                Orientation::Portrait => (short, long),
                Orientation::Landscape => (long, short),
                Orientation::Auto => {
                    if img_w > img_h {
                        (long, short)
                    } else {
                        (short, long)
                    }
                }
            }
        }
    }
}

struct PdfWriter<W> {
    inner: W,
    pos: u64,
    offsets: Vec<u64>,
}

impl<W: Write> PdfWriter<W> {
    fn new(inner: W) -> Self {
        Self {
            inner,
            pos: 0,
            offsets: vec![0],
        }
    }

    fn reserve(&mut self) -> usize {
        self.offsets.push(0);
        self.offsets.len() - 1
    }

    fn begin_object(&mut self, id: usize) -> Result<()> {
        if self.pos > 9_999_999_999 {
            return Err(PdfError::InvalidInput(
                "PDF exceeds classic xref offset limit".into(),
            ));
        }
        self.offsets[id] = self.pos;
        self.write_str(&format!("{id} 0 obj\n"))
    }

    fn write_all_counted(&mut self, buf: &[u8]) -> Result<()> {
        self.write_all(buf)?;
        Ok(())
    }

    fn write_str(&mut self, s: &str) -> Result<()> {
        self.write_all_counted(s.as_bytes())
    }
}

impl<W: Write> Write for PdfWriter<W> {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        let count = self.inner.write(buf)?;
        self.pos += count as u64;
        Ok(count)
    }

    fn flush(&mut self) -> io::Result<()> {
        self.inner.flush()
    }
}

fn has_info_dict(options: &PdfOptions) -> bool {
    options.title.is_some()
        || options.author.is_some()
        || options.subject.is_some()
        || options.keywords.is_some()
        || !options.creator.is_empty()
        || options.creation_date.is_some()
}

fn write_document<W: Write, P: Borrow<PdfPage>, E: From<PdfError>>(
    raw_writer: W,
    pages: impl Iterator<Item = std::result::Result<(P, Option<PhysicalSheet>), E>>,
    options: &PdfOptions,
) -> std::result::Result<(), E> {
    validate_options(options)?;
    let mut w = PdfWriter::new(raw_writer);
    w.write_all_counted(b"%PDF-1.7\n%\xE2\xE3\xCF\xD3\n")?;
    let pages_id = w.reserve();
    let mut kids = Vec::new();
    let mut fonts = TextFonts::default();
    let mut font_ids = Vec::new();
    for (idx, item) in pages.enumerate() {
        let (page, sheet) = item?;
        let page = page.borrow();
        let layout = validate_page(idx, page, options, sheet)?;
        let page_id = write_page(&mut w, pages_id, page, &layout, &mut fonts, &mut font_ids)?;
        kids.push(page_id);
        // The owned page and its compression buffers are dropped before next().
    }
    if kids.is_empty() {
        return Err(PdfError::InvalidInput("pages must not be empty".into()).into());
    }
    if !font_ids.is_empty() {
        write_fonts(&mut w, &fonts, &font_ids)?;
    }
    w.begin_object(pages_id)?;
    w.write_str(&format!("<< /Type /Pages /Count {} /Kids [", kids.len()))?;
    for id in kids {
        w.write_str(&format!(" {id} 0 R"))?;
    }
    w.write_str(" ] >>\nendobj\n")?;
    let catalog_id = w.reserve();
    w.begin_object(catalog_id)?;
    w.write_str(&format!(
        "<< /Type /Catalog /Pages {pages_id} 0 R >>\nendobj\n"
    ))?;
    let info_id = if has_info_dict(options) {
        Some(write_info(&mut w, options)?)
    } else {
        None
    };
    write_xref(&mut w, catalog_id, info_id)?;
    Ok(())
}

fn write_info<W: Write>(w: &mut PdfWriter<W>, options: &PdfOptions) -> Result<usize> {
    let id = w.reserve();
    w.begin_object(id)?;
    let mut dict = String::from("<<");
    if let Some(ref title) = options.title {
        dict.push_str(&format!(" /Title {}", encode_pdf_text_string(title)));
    }
    if let Some(ref author) = options.author {
        dict.push_str(&format!(" /Author {}", encode_pdf_text_string(author)));
    }
    if let Some(ref subject) = options.subject {
        dict.push_str(&format!(" /Subject {}", encode_pdf_text_string(subject)));
    }
    if let Some(ref keywords) = options.keywords {
        dict.push_str(&format!(" /Keywords {}", encode_pdf_text_string(keywords)));
    }
    if !options.creator.is_empty() {
        let encoded = encode_pdf_text_string(&options.creator);
        dict.push_str(&format!(" /Creator {encoded} /Producer {encoded}"));
    }
    if let Some(ref date) = options.creation_date {
        let formatted = if date.starts_with("D:") {
            date.clone()
        } else {
            format!("D:{date}")
        };
        let encoded = encode_pdf_text_string(&formatted);
        dict.push_str(&format!(" /CreationDate {encoded} /ModDate {encoded}"));
    }
    dict.push_str(" >>");
    w.write_str(&format!("{dict}\nendobj\n"))?;
    Ok(id)
}

fn write_fonts<W: Write>(
    w: &mut PdfWriter<W>,
    fonts: &TextFonts,
    font_ids: &[usize],
) -> Result<()> {
    let cid_font = w.reserve();
    let descriptor = w.reserve();
    let font_file = w.reserve();
    let cid_to_gid = w.reserve();
    for (subset, (&type0, chars)) in font_ids.iter().zip(fonts.subsets()).enumerate() {
        let to_unicode = w.reserve();
        w.begin_object(type0)?;
        w.write_str(&format!(
            "<< /Type /Font /Subtype /Type0 /BaseFont /GlyphLessFont \
                 /Encoding /Identity-H /DescendantFonts [ {cid_font} 0 R ] \
                 /ToUnicode {to_unicode} 0 R >>\nendobj\n"
        ))?;
        let cmap = flate_compress(&build_tounicode_cmap(subset, chars))?;
        w.begin_object(to_unicode)?;
        w.write_str(&format!(
            "<< /Length {} /Filter /FlateDecode >>\nstream\n",
            cmap.len()
        ))?;
        w.write_all_counted(&cmap)?;
        w.write_str("\nendstream\nendobj\n")?;
    }
    w.begin_object(cid_font)?;
    w.write_str(&format!(
        "<< /Type /Font /Subtype /CIDFontType2 /BaseFont /GlyphLessFont \
             /CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> \
             /FontDescriptor {descriptor} 0 R /DW {GLYPH_ADVANCE_WIDTH} \
             /CIDToGIDMap {cid_to_gid} 0 R >>\nendobj\n"
    ))?;

    w.begin_object(descriptor)?;
    w.write_str(&format!(
        "<< /Type /FontDescriptor /FontName /GlyphLessFont \
             /Flags 4 /FontBBox [ 0 0 {GLYPH_ADVANCE_WIDTH} 1000 ] /ItalicAngle 0 \
             /Ascent 1000 /Descent 0 /CapHeight 1000 /StemV 80 \
             /FontFile2 {font_file} 0 R >>\nendobj\n"
    ))?;

    let ttf = build_glyphless_ttf();
    let ttf_compressed = flate_compress(&ttf)?;
    w.begin_object(font_file)?;
    w.write_str(&format!(
        "<< /Length {} /Length1 {} /Filter /FlateDecode >>\nstream\n",
        ttf_compressed.len(),
        ttf.len()
    ))?;
    w.write_all_counted(&ttf_compressed)?;
    w.write_str("\nendstream\nendobj\n")?;

    let cid_map_compressed = flate_compress(&build_cid_to_gid_map())?;
    w.begin_object(cid_to_gid)?;
    w.write_str(&format!(
        "<< /Length {} /Filter /FlateDecode >>\nstream\n",
        cid_map_compressed.len()
    ))?;
    w.write_all_counted(&cid_map_compressed)?;
    w.write_str("\nendstream\nendobj\n")?;

    Ok(())
}

fn write_page<W: Write>(
    w: &mut PdfWriter<W>,
    pages_id: usize,
    page: &PdfPage,
    v: &ValidatedPage,
    fonts: &mut TextFonts,
    font_ids: &mut Vec<usize>,
) -> Result<usize> {
    let mut used_fonts = BTreeSet::new();
    let content_raw = build_page_content(page, v, fonts, &mut used_fonts);
    while font_ids.len() < fonts.subsets().len() {
        font_ids.push(w.reserve());
    }
    let mut font_resource = String::new();
    if !used_fonts.is_empty() {
        font_resource.push_str(" /Font <<");
        for index in used_fonts {
            write!(font_resource, " /F{index} {} 0 R", font_ids[index]).unwrap();
        }
        font_resource.push_str(" >>");
    }
    let page_id = w.reserve();
    let img_id = w.reserve();
    let content_id = w.reserve();
    w.begin_object(page_id)?;
    w.write_str(&format!(
        "<< /Type /Page /Parent {pages_id} 0 R \
             /MediaBox [ 0 0 {} {} ] \
             /Resources << /XObject << /Im0 {img_id} 0 R >>{font_resource} >> \
             /Contents {content_id} 0 R >>\nendobj\n",
        fmt_num(v.page_w),
        fmt_num(v.page_h),
    ))?;

    // Image XObject
    w.begin_object(img_id)?;
    write_image_xobject(w, &page.image, v)?;

    // Content stream (image + optional invisible text layer)
    let content_compressed = flate_compress(&content_raw)?;
    w.begin_object(content_id)?;
    w.write_str(&format!(
        "<< /Length {} /Filter /FlateDecode >>\nstream\n",
        content_compressed.len()
    ))?;
    w.write_all_counted(&content_compressed)?;
    w.write_str("\nendstream\nendobj\n")?;
    Ok(page_id)
}

fn write_xref<W: Write>(
    w: &mut PdfWriter<W>,
    catalog_id: usize,
    info_id: Option<usize>,
) -> Result<()> {
    let xref_offset = w.pos;
    let xref_size = w.offsets.len();
    w.write_str(&format!("xref\n0 {xref_size}\n"))?;
    w.write_str("0000000000 65535 f \n")?;
    for idx in 1..xref_size {
        let offset = w.offsets[idx];
        w.write_str(&format!("{offset:010} 00000 n \n"))?;
    }

    let info_entry = match info_id {
        Some(id) => format!(" /Info {id} 0 R"),
        None => String::new(),
    };
    w.write_str(&format!(
        "trailer\n<< /Size {xref_size} /Root {catalog_id} 0 R{info_entry} >>\n\
         startxref\n{xref_offset}\n%%EOF\n"
    ))?;

    Ok(())
}

fn write_image_xobject<W: Write>(
    w: &mut PdfWriter<W>,
    image: &PageImage,
    v: &ValidatedPage,
) -> Result<()> {
    let (cs, bits, data) = match image {
        PageImage::Jpeg(bytes) => {
            let cs = v
                .jpeg_color_space
                .expect("validated JPEG has color space")
                .pdf_name();
            w.write_str(&format!(
                "<< /Type /XObject /Subtype /Image /Width {} /Height {} /ColorSpace {cs} \
                 /BitsPerComponent 8 /Filter /DCTDecode /Length {} >>\nstream\n",
                v.img_w,
                v.img_h,
                bytes.len()
            ))?;
            w.write_all_counted(bytes)?;
            return w.write_str("\nendstream\nendobj\n");
        }
        PageImage::Rgb8 { data, .. } => ("/DeviceRGB", 8, data),
        PageImage::Gray8 { data, .. } => ("/DeviceGray", 8, data),
        PageImage::Bilevel { data, .. } => ("/DeviceGray", 1, data),
    };
    // Indirect Length lets deflate write directly to disk, even for incompressible RGB.
    let length_id = w.reserve();
    w.write_str(&format!(
        "<< /Type /XObject /Subtype /Image /Width {} /Height {} /ColorSpace {cs} \
         /BitsPerComponent {bits} /Filter /FlateDecode /Length {length_id} 0 R >>\nstream\n",
        v.img_w, v.img_h
    ))?;
    let start = w.pos;
    let mut encoder = ZlibEncoder::new(&mut *w, Compression::default());
    if bits == 1 {
        let width = v.img_w as usize;
        let mut packed = vec![0u8; width.div_ceil(8)];
        for row in data.chunks_exact(width) {
            packed.fill(0);
            for (x, &pixel) in row.iter().enumerate() {
                if pixel >= 128 {
                    packed[x / 8] |= 0x80 >> (x % 8);
                }
            }
            encoder.write_all(&packed)?;
        }
    } else {
        encoder.write_all(data)?;
    }
    encoder.finish()?;
    let length = w.pos - start;
    w.write_str("\nendstream\nendobj\n")?;
    w.begin_object(length_id)?;
    w.write_str(&format!("{length}\nendobj\n"))
}

fn build_page_content(
    page: &PdfPage,
    v: &ValidatedPage,
    fonts: &mut TextFonts,
    used_fonts: &mut BTreeSet<usize>,
) -> Vec<u8> {
    let mut s = String::with_capacity(128 + page.text.len() * 96);

    // Draw the page image XObject centred inside the available area.
    s.push_str(&format!(
        "q\n{} 0 0 {} {} {} cm\n/Im0 Do\nQ\n",
        fmt_num(v.draw_w),
        fmt_num(v.draw_h),
        fmt_num(v.offset_x),
        fmt_num(v.offset_y),
    ));

    // Draw invisible text layer (render mode 3) over the image.
    let to_pdf = |p: Point| -> (f64, f64) {
        (
            v.offset_x + f64::from(p.x) * v.scale,
            v.offset_y + (f64::from(v.img_h) - f64::from(p.y)) * v.scale,
        )
    };

    let width_per_cid = f64::from(GLYPH_ADVANCE_WIDTH) / 1000.0;

    for line in &page.text {
        if line.text.is_empty() {
            continue;
        }

        let bl = to_pdf(line.quad.bl);
        let br = to_pdf(line.quad.br);
        let tl = to_pdf(line.quad.tl);

        let dx = br.0 - bl.0;
        let dy = br.1 - bl.1;
        let line_width = dx.hypot(dy);
        let line_height = (tl.0 - bl.0).hypot(tl.1 - bl.1);

        if !line_width.is_finite()
            || !line_height.is_finite()
            || line_width <= 1e-4
            || line_height <= 1e-4
        {
            continue;
        }

        let cos_t = dx / line_width;
        let sin_t = dy / line_width;
        let unscaled_width = (line.text.chars().count() as f64) * width_per_cid * line_height;
        let tz = (line_width / unscaled_width) * 100.0;
        if !tz.is_finite() || tz <= 0.0 {
            continue;
        }

        s.push_str("BT\n");
        s.push_str("3 Tr\n");
        s.push_str(&format!("{} Tz\n", fmt_num(tz)));
        s.push_str(&format!(
            "{} {} {} {} {} {} Tm\n",
            fmt_num(cos_t),
            fmt_num(sin_t),
            fmt_num(-sin_t),
            fmt_num(cos_t),
            fmt_num(bl.0),
            fmt_num(bl.1),
        ));
        let height = fmt_num(line_height);
        let mut current_font = None;
        for ch in line.text.chars() {
            let (font, cid) = fonts.encode(ch);
            if current_font != Some(font) {
                if current_font.is_some() {
                    s.push_str("> Tj\n");
                }
                used_fonts.insert(font);
                write!(s, "/F{font} {height} Tf\n<").unwrap();
                current_font = Some(font);
            }
            write!(s, "{cid:04X}").unwrap();
        }
        s.push_str("> Tj\nET\n");
    }

    s.into_bytes()
}

fn flate_compress(data: &[u8]) -> Result<Vec<u8>> {
    let mut encoder = ZlibEncoder::new(Vec::new(), Compression::default());
    encoder.write_all(data)?;
    Ok(encoder.finish()?)
}

/// Formats a finite floating-point number cleanly for PDF without scientific
/// notation or `-0`.
fn fmt_num(val: f64) -> String {
    if val.abs() < 1e-7 {
        return "0".to_string();
    }
    let formatted = format!("{val:.6}");
    let trimmed = formatted.trim_end_matches('0').trim_end_matches('.');
    if trimmed == "-0" || trimmed.is_empty() {
        "0".to_string()
    } else {
        trimmed.to_string()
    }
}

/// Encodes a Rust UTF-8 string as a PDF text string: literal `(...)` for
/// printable ASCII, or UTF-16BE with BOM `<FEFF...>` for arbitrary Unicode.
fn encode_pdf_text_string(s: &str) -> String {
    if s.bytes().all(|b| (0x20..=0x7E).contains(&b)) {
        let mut out = String::with_capacity(s.len() + 2);
        out.push('(');
        for ch in s.chars() {
            match ch {
                '\\' | '(' | ')' => {
                    out.push('\\');
                    out.push(ch);
                }
                _ => out.push(ch),
            }
        }
        out.push(')');
        out
    } else {
        let mut out = String::with_capacity(s.len() * 4 + 6);
        out.push_str("<FEFF");
        for unit in s.encode_utf16() {
            out.push_str(&format!("{unit:04X}"));
        }
        out.push('>');
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::Cell;

    #[test]
    fn writer_releases_each_page_before_requesting_the_next() {
        struct TrackedPage<'a>(PdfPage, &'a Cell<usize>);

        impl Borrow<PdfPage> for TrackedPage<'_> {
            fn borrow(&self) -> &PdfPage {
                &self.0
            }
        }

        impl Drop for TrackedPage<'_> {
            fn drop(&mut self) {
                self.1.set(self.1.get() + 1);
            }
        }

        let released = Cell::new(0);
        let pages = (0..100).map(|idx| {
            assert_eq!(released.get(), idx);
            let page = PdfPage {
                image: PageImage::Bilevel {
                    width: 9,
                    height: 2,
                    data: vec![255; 18],
                },
                text: vec![],
                dpi: None,
            };
            Result::Ok((TrackedPage(page, &released), None))
        });
        write_document(io::sink(), pages, &PdfOptions::default()).unwrap();
        assert_eq!(released.get(), 100);
    }
}
