//! Builds a searchable PDF from one or more JPEG files, placing a sample
//! invisible text line on each page for manual verification in real viewers.
//!
//! Usage:
//! ```text
//! cargo run --release --example make_pdf -- out.pdf page1.jpg [page2.jpg ...]
//! ```

use std::env;
use std::fs;
use std::path::PathBuf;
use std::process;

use scan_pdf::{write_pdf, PageImage, PdfOptions, PdfPage, Point, Quad, TextLine};

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    if args.len() < 2 {
        eprintln!("Usage: make_pdf <out.pdf> <page1.jpg> [page2.jpg ...]");
        process::exit(2);
    }

    let out_path = PathBuf::from(&args[0]);
    let mut pages = Vec::with_capacity(args.len() - 1);

    for (idx, img_arg) in args[1..].iter().enumerate() {
        let bytes = match fs::read(img_arg) {
            Ok(b) => b,
            Err(e) => {
                eprintln!("Failed to read {img_arg}: {e}");
                process::exit(1);
            }
        };

        let (w, h) = jpeg_dimensions(&bytes).unwrap_or((1000, 1400));
        let left = (w as f32) * 0.08;
        let right = (w as f32) * 0.92;
        let top = (h as f32) * 0.08;
        let bottom = top + ((h as f32) * 0.04).max(16.0);

        let sample_text = TextLine {
            text: format!(
                "ScanWorkshop sample page {} — 扫描工坊示例 (Café 2026)",
                idx + 1
            ),
            quad: Quad::new(
                Point::new(left, top),
                Point::new(right, top),
                Point::new(right, bottom),
                Point::new(left, bottom),
            ),
            confidence: 1.0,
        };

        pages.push(PdfPage {
            image: PageImage::Jpeg(bytes),
            text: vec![sample_text],
            dpi: None,
        });
    }

    let options = PdfOptions {
        title: Some("ScanWorkshop Sample Output".to_string()),
        ..PdfOptions::default()
    };

    if let Err(e) = write_pdf(&pages, &options, &out_path) {
        eprintln!("Failed to write {}: {e}", out_path.display());
        process::exit(1);
    }

    println!(
        "Wrote {} ({} page{})",
        out_path.display(),
        pages.len(),
        if pages.len() == 1 { "" } else { "s" }
    );
}

fn jpeg_dimensions(data: &[u8]) -> Option<(u32, u32)> {
    if data.len() < 4 || data[0] != 0xFF || data[1] != 0xD8 {
        return None;
    }
    let mut pos = 2usize;
    while pos + 1 < data.len() {
        if data[pos] != 0xFF {
            return None;
        }
        while pos < data.len() && data[pos] == 0xFF {
            pos += 1;
        }
        if pos >= data.len() {
            return None;
        }
        let marker = data[pos];
        pos += 1;
        if matches!(marker, 0x01 | 0xD0..=0xD9) {
            continue;
        }
        if pos + 2 > data.len() {
            return None;
        }
        let seg_len = u16::from_be_bytes([data[pos], data[pos + 1]]) as usize;
        if seg_len < 2 || pos + seg_len > data.len() {
            return None;
        }
        if matches!(marker, 0xC0..=0xC2) && seg_len >= 8 {
            let h = u16::from_be_bytes([data[pos + 3], data[pos + 4]]) as u32;
            let w = u16::from_be_bytes([data[pos + 5], data[pos + 6]]) as u32;
            return Some((w, h));
        }
        pos += seg_len;
    }
    None
}
