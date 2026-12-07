use scan_imaging::{
    detect_document, load_image, process_page, save_jpeg, DetectOptions, EnhanceOptions, Filter,
    PageRecipe,
};
use std::{env, error::Error, path::PathBuf, time::Instant};

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = env::args_os().skip(1);
    let usage =
        "usage: scan_demo <photo> <out.jpg> [original|enhance|lighten|grayscale|blackwhite]";
    let input = PathBuf::from(args.next().ok_or(usage)?);
    let output = PathBuf::from(args.next().ok_or(usage)?);
    let filter = match args
        .next()
        .as_deref()
        .map(|s| s.to_string_lossy().to_ascii_lowercase())
        .as_deref()
    {
        None | Some("enhance") => Filter::Enhance,
        Some("original") => Filter::Original,
        Some("lighten") => Filter::Lighten,
        Some("grayscale") => Filter::Grayscale,
        Some("blackwhite") => Filter::BlackWhite,
        _ => return Err(usage.into()),
    };
    if args.next().is_some() {
        return Err(usage.into());
    }
    let total = Instant::now();
    let img = load_image(&input)?;
    let decoded = Instant::now();
    let detection = detect_document(&img, &DetectOptions::default());
    let detected = Instant::now();
    let page = process_page(
        &img,
        &PageRecipe {
            quad: detection.map(|d| d.quad),
            enhance: EnhanceOptions {
                filter,
                ..Default::default()
            },
            ..Default::default()
        },
    )?;
    let processed = Instant::now();
    save_jpeg(&page, &output, 92)?;
    println!("detection={detection:?}");
    println!(
        "{}x{} -> {}x{} ({filter:?})",
        img.width(),
        img.height(),
        page.width(),
        page.height()
    );
    println!(
        "decode={:?} detect={:?} process={:?} save={:?} total={:?}",
        decoded - total,
        detected - decoded,
        processed - detected,
        processed.elapsed(),
        total.elapsed()
    );
    Ok(())
}
