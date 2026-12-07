use std::path::PathBuf;

use lopdf::content::Content;
use lopdf::{Document, Object, ObjectId, Stream};
use scan_pdf::{
    build_pdf, write_pdf, Orientation, PageImage, PageSize, PdfError, PdfOptions, PdfPage, Point,
    Quad, TextLine,
};

// ---------------------------------------------------------------------------
// Deterministic test data generators
// ---------------------------------------------------------------------------

/// Generates a minimal, structurally valid 8-bit JPEG byte stream in memory.
/// Supports `components` in `{1, 3, 4}` (4 = CMYK for rejection testing) and
/// baseline (`SOF0`) or progressive (`SOF2`).
fn make_test_jpeg(width: u16, height: u16, components: u8, progressive: bool) -> Vec<u8> {
    let mut b = Vec::new();
    // SOI
    b.extend_from_slice(&[0xFF, 0xD8]);
    // APP0 (JFIF)
    b.extend_from_slice(&[
        0xFF, 0xE0, 0x00, 0x10, b'J', b'F', b'I', b'F', 0x00, 0x01, 0x01, 0x00, 0x00, 0x01, 0x00,
        0x01, 0x00, 0x00,
    ]);
    // DQT (1 quantization table, all 1s)
    b.extend_from_slice(&[0xFF, 0xDB, 0x00, 0x43, 0x00]);
    b.extend_from_slice(&[1u8; 64]);
    // SOF0 or SOF2
    let sof_marker = if progressive { 0xC2 } else { 0xC0 };
    let sof_len = 8u16 + 3 * u16::from(components);
    b.extend_from_slice(&[0xFF, sof_marker]);
    b.extend_from_slice(&sof_len.to_be_bytes());
    b.push(8); // 8-bit precision
    b.extend_from_slice(&height.to_be_bytes());
    b.extend_from_slice(&width.to_be_bytes());
    b.push(components);
    for c in 1..=components {
        b.extend_from_slice(&[c, 0x11, 0x00]);
    }
    // SOS
    let sos_len = 6u16 + 2 * u16::from(components);
    b.extend_from_slice(&[0xFF, 0xDA]);
    b.extend_from_slice(&sos_len.to_be_bytes());
    b.push(components);
    for c in 1..=components {
        b.extend_from_slice(&[c, 0x00]);
    }
    b.extend_from_slice(&[0x00, 0x3F, 0x00]);
    // Minimal entropy-coded payload including a byte-stuffed 0xFF 0x00 sequence
    b.extend_from_slice(&[0x7F, 0xFF, 0x00, 0x12, 0x34]);
    // EOI
    b.extend_from_slice(&[0xFF, 0xD9]);
    b
}

fn make_gray_page(width: u32, height: u32, text: Vec<TextLine>, dpi: Option<f32>) -> PdfPage {
    let mut data = Vec::with_capacity((width * height) as usize);
    for y in 0..height {
        for x in 0..width {
            data.push(((x * 13 + y * 7) % 256) as u8);
        }
    }
    PdfPage {
        image: PageImage::Gray8 {
            width,
            height,
            data,
        },
        text,
        dpi,
    }
}

fn mediabox_of_page(doc: &Document, page_index_0: usize) -> [f64; 4] {
    let pages: Vec<ObjectId> = doc.get_pages().into_values().collect();
    let page_id = pages[page_index_0];
    let dict = doc.get_dictionary(page_id).expect("page dict");
    let arr = dict
        .get(b"MediaBox")
        .expect("MediaBox")
        .as_array()
        .expect("MediaBox array");
    assert_eq!(arr.len(), 4);
    let to_f64 = |o: &Object| match o {
        Object::Integer(i) => *i as f64,
        Object::Real(r) => f64::from(*r),
        other => panic!("unexpected MediaBox element: {other:?}"),
    };
    [
        to_f64(&arr[0]),
        to_f64(&arr[1]),
        to_f64(&arr[2]),
        to_f64(&arr[3]),
    ]
}

fn decode_pdf_text_string(obj: &Object) -> String {
    let bytes = obj.as_str().expect("PDF string bytes");
    if bytes.starts_with(&[0xFE, 0xFF]) {
        let units: Vec<u16> = bytes[2..]
            .chunks_exact(2)
            .map(|c| u16::from_be_bytes([c[0], c[1]]))
            .collect();
        String::from_utf16(&units).expect("valid UTF-16BE")
    } else {
        String::from_utf8(bytes.to_vec()).expect("valid ASCII/UTF-8")
    }
}

// ---------------------------------------------------------------------------
// Test 1: Structure — page count, MediaBox per PageSize & Orientation, metadata
// ---------------------------------------------------------------------------

#[test]
fn physical_layout_rejects_a_sheet_that_would_clip_the_cards() {
    let page = make_gray_page(210, 297, vec![], None);
    let layout = scan_pdf::PhysicalSheet {
        paper_mm: (210.0, 297.0),
        content_mm: (180.0, 110.0),
    };
    let options = PdfOptions {
        page_size: PageSize::A5,
        ..Default::default()
    };
    // Validation runs before the destination is opened.
    let path = std::env::temp_dir().join(format!("card_fit_{}.pdf", std::process::id()));
    let error = scan_pdf::write_pdf_with_sheet_sizes(&[page], &options, &[Some(layout)], &path)
        .unwrap_err();
    assert!(matches!(error, PdfError::InvalidInput(_)));
    assert!(!path.exists());
}

#[test]
fn structure_mediabox_orientations_and_metadata() {
    // Portrait image (100x200) and landscape image (300x150).
    let portrait = make_gray_page(100, 200, vec![], Some(72.0));
    let landscape = make_gray_page(300, 150, vec![], Some(144.0));

    // FitImage: pixels * 72 / dpi
    let opts = PdfOptions {
        page_size: PageSize::FitImage,
        title: Some("ScanWorkshop 报告".to_string()),
        author: Some("Alice (Tester)".to_string()),
        subject: Some("OCR Verification".to_string()),
        keywords: Some("scan, pdf, rust".to_string()),
        creator: "ScanWorkshop".to_string(),
        creation_date: Some("20261205213000+08'00'".to_string()),
        ..PdfOptions::default()
    };
    let bytes = build_pdf(&[portrait.clone(), landscape.clone()], &opts).expect("build FitImage");
    assert!(bytes.starts_with(b"%PDF-1.7\n"));

    let doc = Document::load_mem(&bytes).expect("lopdf parses output");
    assert_eq!(doc.get_pages().len(), 2);
    assert_eq!(mediabox_of_page(&doc, 0), [0.0, 0.0, 100.0, 200.0]);
    assert_eq!(mediabox_of_page(&doc, 1), [0.0, 0.0, 150.0, 75.0]);

    // Verify metadata fields in /Info
    let info_id = doc
        .trailer
        .get(b"Info")
        .expect("Info ref")
        .as_reference()
        .expect("Info ObjectId");
    let info = doc.get_dictionary(info_id).expect("Info dict");
    assert_eq!(
        decode_pdf_text_string(info.get(b"Title").unwrap()),
        "ScanWorkshop 报告"
    );
    assert_eq!(
        decode_pdf_text_string(info.get(b"Author").unwrap()),
        "Alice (Tester)"
    );
    assert_eq!(
        decode_pdf_text_string(info.get(b"Subject").unwrap()),
        "OCR Verification"
    );
    assert_eq!(
        decode_pdf_text_string(info.get(b"Keywords").unwrap()),
        "scan, pdf, rust"
    );
    assert_eq!(
        decode_pdf_text_string(info.get(b"Creator").unwrap()),
        "ScanWorkshop"
    );
    assert_eq!(
        decode_pdf_text_string(info.get(b"Producer").unwrap()),
        "ScanWorkshop"
    );
    assert_eq!(
        decode_pdf_text_string(info.get(b"CreationDate").unwrap()),
        "D:20261205213000+08'00'"
    );

    // Verify all fixed page sizes & orientations
    let cases: [(PageSize, (f64, f64)); 7] = [
        (PageSize::A3, (842.0, 1191.0)),
        (PageSize::A4, (595.0, 842.0)),
        (PageSize::A5, (420.0, 595.0)),
        (PageSize::B5, (516.0, 729.0)),
        (PageSize::Letter, (612.0, 792.0)),
        (PageSize::Legal, (612.0, 1008.0)),
        (
            PageSize::Custom {
                width_pt: 300.0,
                height_pt: 500.0,
            },
            (300.0, 500.0),
        ),
    ];

    for (page_size, (short, long)) in cases {
        // Auto: page 0 is portrait, page 1 is landscape
        let auto_bytes = build_pdf(
            &[portrait.clone(), landscape.clone()],
            &PdfOptions {
                page_size,
                orientation: Orientation::Auto,
                margin_pt: 12.0,
                ..PdfOptions::default()
            },
        )
        .expect("build Auto");
        let auto_doc = Document::load_mem(&auto_bytes).expect("parse Auto");
        assert_eq!(mediabox_of_page(&auto_doc, 0), [0.0, 0.0, short, long]);
        assert_eq!(mediabox_of_page(&auto_doc, 1), [0.0, 0.0, long, short]);

        // Forced Portrait
        let port_bytes = build_pdf(
            std::slice::from_ref(&landscape),
            &PdfOptions {
                page_size,
                orientation: Orientation::Portrait,
                ..PdfOptions::default()
            },
        )
        .expect("build Portrait");
        let port_doc = Document::load_mem(&port_bytes).expect("parse Portrait");
        assert_eq!(mediabox_of_page(&port_doc, 0), [0.0, 0.0, short, long]);

        // Forced Landscape
        let land_bytes = build_pdf(
            std::slice::from_ref(&portrait),
            &PdfOptions {
                page_size,
                orientation: Orientation::Landscape,
                ..PdfOptions::default()
            },
        )
        .expect("build Landscape");
        let land_doc = Document::load_mem(&land_bytes).expect("parse Landscape");
        assert_eq!(mediabox_of_page(&land_doc, 0), [0.0, 0.0, long, short]);
    }
}

// ---------------------------------------------------------------------------
// Test 2: JPEG pass-through, progressive/greyscale support, CMYK & truncation
// ---------------------------------------------------------------------------

#[test]
fn jpeg_passthrough_and_rejections() {
    let rgb_jpeg = make_test_jpeg(320, 240, 3, false);
    let gray_prog_jpeg = make_test_jpeg(160, 120, 1, true);

    let pages = vec![
        PdfPage {
            image: PageImage::Jpeg(rgb_jpeg.clone()),
            text: vec![],
            dpi: Some(200.0),
        },
        PdfPage {
            image: PageImage::Jpeg(gray_prog_jpeg.clone()),
            text: vec![],
            dpi: Some(200.0),
        },
    ];

    let pdf_bytes = build_pdf(&pages, &PdfOptions::default()).expect("JPEG PDF build");

    // Exact JPEG bytes must appear verbatim in the PDF output
    assert!(
        pdf_bytes.windows(rgb_jpeg.len()).any(|w| w == rgb_jpeg),
        "exact RGB JPEG bytes not found in PDF"
    );
    assert!(
        pdf_bytes
            .windows(gray_prog_jpeg.len())
            .any(|w| w == gray_prog_jpeg),
        "exact greyscale progressive JPEG bytes not found in PDF"
    );

    // Verify XObject metadata via lopdf
    let doc = Document::load_mem(&pdf_bytes).expect("parse JPEG PDF");
    let page_ids: Vec<ObjectId> = doc.get_pages().into_values().collect();
    let get_img_stream = |idx: usize| -> &Stream {
        let pdict = doc.get_dictionary(page_ids[idx]).unwrap();
        let res = pdict.get(b"Resources").unwrap().as_dict().unwrap();
        let xobj = res.get(b"XObject").unwrap().as_dict().unwrap();
        let im_ref = xobj.get(b"Im0").unwrap().as_reference().unwrap();
        doc.get_object(im_ref).unwrap().as_stream().unwrap()
    };

    let s0 = get_img_stream(0);
    assert_eq!(s0.content, rgb_jpeg);
    assert_eq!(
        s0.dict.get(b"Filter").unwrap().as_name().unwrap(),
        b"DCTDecode"
    );
    assert_eq!(
        s0.dict.get(b"ColorSpace").unwrap().as_name().unwrap(),
        b"DeviceRGB"
    );
    assert_eq!(s0.dict.get(b"Width").unwrap().as_i64().unwrap(), 320);
    assert_eq!(s0.dict.get(b"Height").unwrap().as_i64().unwrap(), 240);

    let s1 = get_img_stream(1);
    assert_eq!(s1.content, gray_prog_jpeg);
    assert_eq!(
        s1.dict.get(b"ColorSpace").unwrap().as_name().unwrap(),
        b"DeviceGray"
    );

    // CMYK (4-component) JPEG must be rejected with UnsupportedImage
    let cmyk_jpeg = make_test_jpeg(100, 100, 4, false);
    let err = build_pdf(
        &[PdfPage {
            image: PageImage::Jpeg(cmyk_jpeg),
            text: vec![],
            dpi: None,
        }],
        &PdfOptions::default(),
    )
    .expect_err("CMYK JPEG must fail");
    assert!(matches!(err, PdfError::UnsupportedImage(_)), "got {err:?}");

    // Truncated JPEG (missing EOI) must be rejected with UnsupportedImage
    let truncated_no_eoi = rgb_jpeg[..rgb_jpeg.len() - 2].to_vec();
    let err = build_pdf(
        &[PdfPage {
            image: PageImage::Jpeg(truncated_no_eoi),
            text: vec![],
            dpi: None,
        }],
        &PdfOptions::default(),
    )
    .expect_err("truncated JPEG (no EOI) must fail");
    assert!(matches!(err, PdfError::UnsupportedImage(_)), "got {err:?}");

    // Truncated JPEG (cut in header before SOF) must be rejected with UnsupportedImage
    let truncated_header = rgb_jpeg[..20].to_vec();
    let err = build_pdf(
        &[PdfPage {
            image: PageImage::Jpeg(truncated_header),
            text: vec![],
            dpi: None,
        }],
        &PdfOptions::default(),
    )
    .expect_err("truncated JPEG (header) must fail");
    assert!(matches!(err, PdfError::UnsupportedImage(_)), "got {err:?}");
}

// ---------------------------------------------------------------------------
// Test 3: Searchable text layer round trip (Chinese, Japanese, Latin accents,
//         digits, punctuation, and non-BMP U+20BB7)
// ---------------------------------------------------------------------------

#[test]
fn text_layer_unicode_and_non_bmp_round_trip() {
    let expected_lines = [
        "扫描工坊测试文档".to_string(),
        "スキャン・ひらがなカタカナ".to_string(),
        "Café résumé naïve über Ångström".to_string(),
        "2026-12-05 (v1.0) #42: 100%!".to_string(),
        "𠮷野家・扫描ＡＢＣ，￥１２３！①™😀e\u{301}👩\u{200D}💻✈\u{FE0F}".to_string(),
    ];

    let text_lines: Vec<TextLine> = expected_lines
        .iter()
        .enumerate()
        .map(|(i, text)| {
            let y_top = 40.0 + (i as f32) * 50.0;
            let y_bot = y_top + 28.0;
            TextLine {
                text: text.clone(),
                quad: Quad::new(
                    Point::new(30.0, y_top),
                    Point::new(530.0, y_top),
                    Point::new(530.0, y_bot),
                    Point::new(30.0, y_bot),
                ),
                confidence: 0.99,
            }
        })
        .collect();

    let page = make_gray_page(600, 400, text_lines, Some(72.0));
    let pdf_bytes = build_pdf(&[page], &PdfOptions::default()).expect("build searchable PDF");

    let extracted = pdf_extract::extract_text_from_mem(&pdf_bytes).expect("extract OCR text");
    // pdf-extract adds blank lines for the vertical gap between OCR quads.
    let actual: Vec<_> = extracted.lines().filter(|s| !s.is_empty()).collect();
    assert_eq!(actual, expected_lines);

    let doc = Document::load_mem(&pdf_bytes).unwrap();
    let fonts = doc.get_page_fonts(doc.get_pages()[&1]).unwrap();
    let font = fonts[b"F0".as_slice()];
    assert_eq!(font.get(b"Subtype").unwrap().as_name().unwrap(), b"Type0");
    assert_eq!(
        font.get(b"Encoding").unwrap().as_name().unwrap(),
        b"Identity-H"
    );
    let id = font.get(b"ToUnicode").unwrap().as_reference().unwrap();
    let stream = doc.get_object(id).unwrap().as_stream().unwrap();
    let cmap = String::from_utf8(stream.decompressed_content().unwrap()).unwrap();
    assert!(cmap.lines().any(|line| line.ends_with(" <D842DFB7>"))); // 𠮷
}

// ---------------------------------------------------------------------------
// Test 4: Text geometry — baseline placement, font size, Tz scaling, rotation
// ---------------------------------------------------------------------------

#[test]
fn text_geometry_horizontal_and_rotated_baseline() {
    // 400x500 image at 72 DPI -> FitImage page is 400x500 pt (1 px == 1 pt).
    let horiz = TextLine {
        text: "HelloWorld".to_string(), // 10 CIDs
        quad: Quad::new(
            Point::new(100.0, 50.0),
            Point::new(300.0, 50.0),
            Point::new(300.0, 70.0),
            Point::new(100.0, 70.0),
        ),
        confidence: 1.0,
    };

    // Rotated line using exact 3-4-5 triangle (cos=0.8, sin=0.6 in PDF coords):
    // PDF bl = (50, 100)  => pixel bl = (50, 400)
    // PDF br = (170, 190) => pixel br = (170, 310) (width = 150)
    // PDF tl = (35, 120)  => pixel tl = (35, 380)  (height = 25, perpendicular up)
    // PDF tr = (155, 210) => pixel tr = (155, 290)
    let rotated = TextLine {
        text: "Rotated𠮷😀!".to_string(), // Each scalar advances by one CID.
        quad: Quad::new(
            Point::new(35.0, 380.0),
            Point::new(155.0, 290.0),
            Point::new(170.0, 310.0),
            Point::new(50.0, 400.0),
        ),
        confidence: 1.0,
    };

    let page = make_gray_page(400, 500, vec![horiz, rotated], Some(72.0));
    let pdf_bytes = build_pdf(&[page], &PdfOptions::default()).expect("build geometry PDF");

    let doc = Document::load_mem(&pdf_bytes).expect("parse geometry PDF");
    let page_id = *doc.get_pages().values().next().unwrap();
    let content = Content::decode(&doc.get_page_content(page_id)).unwrap();

    struct RunParams {
        tr: i64,
        tf: f64,
        tz: f64,
        tm: [f64; 6],
        num_cids: usize,
    }

    let obj_f64 = |o: &Object| match o {
        Object::Integer(i) => *i as f64,
        Object::Real(r) => f64::from(*r),
        other => panic!("expected numeric operand, got {other:?}"),
    };

    let mut runs = Vec::new();
    let (mut cur_tr, mut cur_tf, mut cur_tz, mut cur_tm) = (0i64, 0.0, 100.0, [0.0; 6]);
    for op in &content.operations {
        match op.operator.as_str() {
            "Tr" => cur_tr = op.operands[0].as_i64().unwrap(),
            "Tf" => cur_tf = obj_f64(&op.operands[1]),
            "Tz" => cur_tz = obj_f64(&op.operands[0]),
            "Tm" => {
                for (i, slot) in cur_tm.iter_mut().enumerate() {
                    *slot = obj_f64(&op.operands[i]);
                }
            }
            "Tj" => {
                let raw = op.operands[0].as_str().unwrap();
                runs.push(RunParams {
                    tr: cur_tr,
                    tf: cur_tf,
                    tz: cur_tz,
                    tm: cur_tm,
                    num_cids: raw.len() / 2,
                });
            }
            _ => {}
        }
    }

    assert_eq!(runs.len(), 2);

    // Run 0: horizontal line on PDF baseline (100, 430) -> (300, 430), height = 20
    let r0 = &runs[0];
    assert_eq!(r0.tr, 3);
    assert!((r0.tf - 20.0).abs() < 1e-4);
    let expected_tm0 = [1.0, 0.0, 0.0, 1.0, 100.0, 430.0];
    for (actual, expected) in r0.tm.iter().zip(expected_tm0.iter()) {
        assert!(
            (actual - expected).abs() < 1e-4,
            "run 0 Tm mismatch: {actual} vs {expected}"
        );
    }
    let advance0 = (r0.num_cids as f64) * 0.5 * r0.tf * (r0.tz / 100.0);
    assert!((advance0 - 200.0).abs() < 1e-3, "advance0 = {advance0}");

    // Run 1: rotated line on PDF baseline (50, 100) -> (170, 190), height = 25
    let r1 = &runs[1];
    assert_eq!(r1.tr, 3);
    assert_eq!(r1.num_cids, 10);
    assert!((r1.tf - 25.0).abs() < 1e-4);
    let expected_tm1 = [0.8, 0.6, -0.6, 0.8, 50.0, 100.0];
    for (actual, expected) in r1.tm.iter().zip(expected_tm1.iter()) {
        assert!(
            (actual - expected).abs() < 1e-4,
            "run 1 Tm mismatch: {actual} vs {expected}"
        );
    }
    let advance1 = (r1.num_cids as f64) * 0.5 * r1.tf * (r1.tz / 100.0);
    assert!((advance1 - 150.0).abs() < 1e-3, "advance1 = {advance1}");
    // Endpoint of the text run in PDF user space: [advance1, 0, 1] * Tm == br = (170, 190)
    let end_x = r1.tm[0] * advance1 + r1.tm[4];
    let end_y = r1.tm[1] * advance1 + r1.tm[5];
    assert!((end_x - 170.0).abs() < 1e-3, "end_x = {end_x}");
    assert!((end_y - 190.0).abs() < 1e-3, "end_y = {end_y}");
}

// ---------------------------------------------------------------------------
// Test 5: Raw image variants (Rgb8, Gray8, Bilevel) decode back to exact pixels
// ---------------------------------------------------------------------------

#[test]
fn raw_image_variants_decode_back_to_same_pixels() {
    let (rgb_w, rgb_h) = (17u32, 13u32);
    let mut rgb_data = Vec::with_capacity((rgb_w * rgb_h * 3) as usize);
    for y in 0..rgb_h {
        for x in 0..rgb_w {
            rgb_data.push((x * 15) as u8);
            rgb_data.push((y * 19) as u8);
            rgb_data.push(((x + y) * 9) as u8);
        }
    }

    let (gray_w, gray_h) = (19u32, 11u32);
    let mut gray_data = Vec::with_capacity((gray_w * gray_h) as usize);
    for y in 0..gray_h {
        for x in 0..gray_w {
            gray_data.push(((x * 11 + y * 23) % 256) as u8);
        }
    }

    // Non-multiple-of-8 width exercises bit-packing and row-end padding.
    let (bw_w, bw_h) = (13u32, 9u32);
    let mut bw_data = Vec::with_capacity((bw_w * bw_h) as usize);
    for y in 0..bw_h {
        for x in 0..bw_w {
            bw_data.push(if (x + y * 2) % 3 == 0 { 255 } else { 0 });
        }
    }

    let pages = vec![
        PdfPage {
            image: PageImage::Rgb8 {
                width: rgb_w,
                height: rgb_h,
                data: rgb_data.clone(),
            },
            text: vec![],
            dpi: None,
        },
        PdfPage {
            image: PageImage::Gray8 {
                width: gray_w,
                height: gray_h,
                data: gray_data.clone(),
            },
            text: vec![],
            dpi: None,
        },
        PdfPage {
            image: PageImage::Bilevel {
                width: bw_w,
                height: bw_h,
                data: bw_data.clone(),
            },
            text: vec![],
            dpi: None,
        },
    ];

    let pdf_bytes = build_pdf(&pages, &PdfOptions::default()).expect("build raw image PDF");
    let doc = Document::load_mem(&pdf_bytes).expect("parse raw image PDF");
    let page_ids: Vec<ObjectId> = doc.get_pages().into_values().collect();
    assert_eq!(page_ids.len(), 3);

    let img_stream = |idx: usize| -> &Stream {
        let pdict = doc.get_dictionary(page_ids[idx]).unwrap();
        let xobj = pdict
            .get(b"Resources")
            .unwrap()
            .as_dict()
            .unwrap()
            .get(b"XObject")
            .unwrap()
            .as_dict()
            .unwrap();
        let im_ref = xobj.get(b"Im0").unwrap().as_reference().unwrap();
        doc.get_object(im_ref).unwrap().as_stream().unwrap()
    };

    // Page 0: Rgb8
    let s_rgb = img_stream(0);
    assert_eq!(
        s_rgb.dict.get(b"ColorSpace").unwrap().as_name().unwrap(),
        b"DeviceRGB"
    );
    assert_eq!(
        s_rgb
            .dict
            .get(b"BitsPerComponent")
            .unwrap()
            .as_i64()
            .unwrap(),
        8
    );
    assert_eq!(s_rgb.decompressed_content().unwrap(), rgb_data);

    // Page 1: Gray8
    let s_gray = img_stream(1);
    assert_eq!(
        s_gray.dict.get(b"ColorSpace").unwrap().as_name().unwrap(),
        b"DeviceGray"
    );
    assert_eq!(
        s_gray
            .dict
            .get(b"BitsPerComponent")
            .unwrap()
            .as_i64()
            .unwrap(),
        8
    );
    assert_eq!(s_gray.decompressed_content().unwrap(), gray_data);

    // Page 2: Bilevel (1-bit MSB-first packed rows)
    let s_bw = img_stream(2);
    assert_eq!(
        s_bw.dict.get(b"ColorSpace").unwrap().as_name().unwrap(),
        b"DeviceGray"
    );
    assert_eq!(
        s_bw.dict
            .get(b"BitsPerComponent")
            .unwrap()
            .as_i64()
            .unwrap(),
        1
    );
    let packed = s_bw.decompressed_content().unwrap();
    let row_bytes = (bw_w as usize).div_ceil(8);
    assert_eq!(packed.len(), row_bytes * bw_h as usize);

    let mut unpacked = Vec::with_capacity(bw_data.len());
    for y in 0..bw_h as usize {
        let row = &packed[y * row_bytes..(y + 1) * row_bytes];
        for x in 0..bw_w as usize {
            let bit = (row[x / 8] >> (7 - (x % 8))) & 1;
            unpacked.push(if bit == 1 { 255 } else { 0 });
        }
    }
    assert_eq!(unpacked, bw_data);
}

// ---------------------------------------------------------------------------
// Test 6: Reproducibility and write_pdf == build_pdf
// ---------------------------------------------------------------------------

#[test]
fn reproducibility_and_write_pdf_matches_build_pdf() {
    let pages = vec![
        PdfPage {
            image: PageImage::Jpeg(make_test_jpeg(200, 150, 3, false)),
            text: vec![TextLine {
                text: "Deterministic Page 1 — 确定性".to_string(),
                quad: Quad::new(
                    Point::new(10.0, 20.0),
                    Point::new(180.0, 20.0),
                    Point::new(180.0, 40.0),
                    Point::new(10.0, 40.0),
                ),
                confidence: 0.95,
            }],
            dpi: Some(150.0),
        },
        make_gray_page(64, 48, vec![], Some(200.0)),
    ];

    let options = PdfOptions {
        page_size: PageSize::A4,
        orientation: Orientation::Auto,
        margin_pt: 18.0,
        title: Some("Reproducible".to_string()),
        creation_date: None,
        ..PdfOptions::default()
    };

    let run1 = build_pdf(&pages, &options).expect("run 1");
    let run2 = build_pdf(&pages, &options).expect("run 2");
    let doc = Document::load_mem(&run1).unwrap();
    assert!(run1[doc.xref_start..].starts_with(b"xref\n"));
    for &(id, generation) in doc.objects.keys() {
        let lopdf::xref::XrefEntry::Normal { offset, .. } = doc.reference_table.entries[&id] else {
            panic!("expected a classic xref entry for object {id}");
        };
        assert!(run1[offset as usize..].starts_with(format!("{id} {generation} obj\n").as_bytes()));
    }
    assert_eq!(
        run1, run2,
        "two build_pdf runs must produce identical bytes"
    );

    let tmp_path: PathBuf =
        std::env::temp_dir().join(format!("scan_pdf_test_repro_{}.pdf", std::process::id()));
    write_pdf(&pages, &options, &tmp_path).expect("write_pdf");
    let from_disk = std::fs::read(&tmp_path).expect("read back written PDF");
    let _ = std::fs::remove_file(&tmp_path);

    assert_eq!(
        from_disk, run1,
        "write_pdf output must be byte-for-byte identical to build_pdf"
    );
}

#[test]
fn writer_input_validation_and_fixed_page_margins() {
    // Empty pages
    assert!(matches!(
        build_pdf(&[], &PdfOptions::default()),
        Err(PdfError::InvalidInput(_))
    ));

    // Bad raw image buffer length
    let bad_rgb = PdfPage {
        image: PageImage::Rgb8 {
            width: 10,
            height: 10,
            data: vec![0u8; 10],
        },
        text: vec![],
        dpi: None,
    };
    assert!(matches!(
        build_pdf(&[bad_rgb], &PdfOptions::default()),
        Err(PdfError::InvalidInput(_))
    ));

    // Margin exceeding page dimensions
    let ok_page = make_gray_page(100, 100, vec![], None);
    let huge_margin = PdfOptions {
        page_size: PageSize::A5,
        margin_pt: 300.0,
        ..PdfOptions::default()
    };
    assert!(matches!(
        build_pdf(std::slice::from_ref(&ok_page), &huge_margin),
        Err(PdfError::InvalidInput(_))
    ));

    // Invalid DPI
    let bad_dpi = PdfOptions {
        default_dpi: 0.0,
        ..PdfOptions::default()
    };
    assert!(matches!(
        build_pdf(std::slice::from_ref(&ok_page), &bad_dpi),
        Err(PdfError::InvalidInput(_))
    ));

    // Fixed page with margin: 100x100 image inside 200x300 Custom page with 20pt margin
    // Available box = 160x260 -> scale = 1.6 -> drawn 160x160 centred at (20, 70)
    let page = make_gray_page(
        100,
        100,
        vec![TextLine {
            text: "AB".to_string(),
            quad: Quad::new(
                Point::new(10.0, 20.0),
                Point::new(60.0, 20.0),
                Point::new(60.0, 30.0),
                Point::new(10.0, 30.0),
            ),
            confidence: 1.0,
        }],
        None,
    );
    let opts = PdfOptions {
        page_size: PageSize::Custom {
            width_pt: 200.0,
            height_pt: 300.0,
        },
        orientation: Orientation::Portrait,
        margin_pt: 20.0,
        ..PdfOptions::default()
    };
    let bytes = build_pdf(&[page], &opts).expect("build fixed page with margin");
    let doc = Document::load_mem(&bytes).unwrap();
    let page_id = *doc.get_pages().values().next().unwrap();
    let content = Content::decode(&doc.get_page_content(page_id)).unwrap();

    let obj_f64 = |o: &Object| match o {
        Object::Integer(i) => *i as f64,
        Object::Real(r) => f64::from(*r),
        other => panic!("expected numeric operand, got {other:?}"),
    };

    // Check image cm transform: 160 0 0 160 20 70 cm
    let cm = content
        .operations
        .iter()
        .find(|op| op.operator == "cm")
        .expect("image cm op");
    assert!((obj_f64(&cm.operands[0]) - 160.0).abs() < 1e-4);
    assert!((obj_f64(&cm.operands[3]) - 160.0).abs() < 1e-4);
    assert!((obj_f64(&cm.operands[4]) - 20.0).abs() < 1e-4);
    assert!((obj_f64(&cm.operands[5]) - 70.0).abs() < 1e-4);

    // Check text Tm baseline origin: bl=(10, 30) px -> (20 + 16, 70 + 70*1.6) = (36, 182)
    let tm = content
        .operations
        .iter()
        .find(|op| op.operator == "Tm")
        .expect("text Tm op");
    assert!((obj_f64(&tm.operands[4]) - 36.0).abs() < 1e-4);
    assert!((obj_f64(&tm.operands[5]) - 182.0).abs() < 1e-4);
}
