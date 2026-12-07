use std::{env, error::Error, path::PathBuf, time::Instant};

use scan_ocr::{OcrEngine, OcrOptions};

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = env::args_os().skip(1);
    let image_path = args.next().filter(|_| args.next().is_none()).ok_or(
        "usage: cargo run --release --example ocr_demo -- <image> (optional SCAN_OCR_MODELS)",
    )?;
    let models = env::var_os("SCAN_OCR_MODELS").map_or_else(
        || PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../models/ppocrv5"),
        PathBuf::from,
    );
    let image = image::open(image_path)?.into_rgb8();
    let start = Instant::now();
    let engine = OcrEngine::from_dir(&models)?;
    let load = start.elapsed();
    let (lines, timings) = engine.recognize_with_timings(&image, &OcrOptions::default())?;
    for line in &lines {
        println!("{:.3}\t{}", line.confidence, line.text);
    }
    eprintln!(
        "{} lines | load {:.1} ms | detect {:.1} ms | recognise {:.1} ms | page {:.1} ms",
        lines.len(),
        load.as_secs_f64() * 1_000.0,
        timings.detect.as_secs_f64() * 1_000.0,
        timings.recognize.as_secs_f64() * 1_000.0,
        (timings.detect + timings.recognize).as_secs_f64() * 1_000.0,
    );
    Ok(())
}
