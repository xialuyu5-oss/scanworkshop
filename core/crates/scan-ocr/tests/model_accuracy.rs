use std::{env, fs, path::PathBuf, time::Instant};

use fontdue::{Font, FontSettings};
use image::Rgb;
use scan_ocr::{OcrEngine, OcrOptions, RgbImage};

#[derive(Clone, Copy, PartialEq, Eq)]
enum Script {
    Simplified,
    Traditional,
    Japanese,
    Latin,
}

use Script::{Japanese, Latin, Simplified, Traditional};

const WIDTH: u32 = 1440;
const HEIGHT: u32 = 2036;
const TOP: u32 = 52;
const PITCH: u32 = 64;

const LINES: &[(Script, &str)] = &[
    (Simplified, "请检查扫描结果"),
    (Traditional, "請確認文件內容"),
    (Japanese, "日本語の文書を読み取る"),
    (Latin, "Scan Workshop"),
    (Latin, "1234567890"),
    (Simplified, "文档编号 ABC123"),
    (Traditional, "掃描工坊"),
    (Japanese, "設定を保存しました"),
    (Latin, "The quick brown fox"),
    (Latin, "2468135790"),
    (Simplified, "欢迎使用文档扫描"),
    (Traditional, "國立臺灣大學"),
    (Japanese, "スキャンした画像"),
    (Latin, "Save the document"),
    (Japanese, "ページ 123"),
    (Simplified, "图像处理完成"),
    (Traditional, "這是一份測試文件"),
    (Japanese, "結果を確認してください"),
    (Latin, "Local text recognition"),
    (Latin, "9081726354"),
    (Simplified, "人工智能识别技术"),
    (Traditional, "檔案管理系統"),
    (Japanese, "次のページへ進む"),
    (Latin, "Good morning"),
    (Simplified, "设备编号 ZX789"),
    (Simplified, "打印文档和图像"),
    (Traditional, "資料處理完成"),
    (Japanese, "東京都の天気予報"),
    (Latin, "Reading a printed page"),
    (Latin, "Page 42 of 90"),
];

const CJK_FALLBACKS: &[(&str, u32)] = &[
    ("/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc", 0),
    (
        "/usr/share/fonts/google-noto-cjk/NotoSansCJK-Regular.ttc",
        0,
    ),
    ("/usr/share/fonts/opentype/noto/NotoSerifCJK-Regular.ttc", 0),
];

fn find_font(script: Script) -> Option<Font> {
    let candidates: &[(&str, u32)] = match script {
        Simplified => &[
            ("C:/Windows/Fonts/msyh.ttc", 0),
            ("/System/Library/Fonts/PingFang.ttc", 0),
            ("/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc", 2),
            ("/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc", 0),
        ],
        Traditional => &[
            ("C:/Windows/Fonts/msjh.ttc", 0),
            ("C:/Windows/Fonts/msyh.ttc", 0),
            ("/System/Library/Fonts/PingFang.ttc", 2),
            ("/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc", 3),
            ("/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc", 0),
        ],
        Japanese => &[
            ("C:/Windows/Fonts/meiryo.ttc", 0),
            ("/System/Library/Fonts/ヒラギノ角ゴシック W3.ttc", 0),
            ("/usr/share/fonts/opentype/ipag.ttf", 0),
        ],
        Latin => &[
            ("C:/Windows/Fonts/arial.ttf", 0),
            ("/System/Library/Fonts/Supplemental/Arial.ttf", 0),
            (
                "/usr/share/fonts/truetype/liberation2/LiberationSans-Regular.ttf",
                0,
            ),
            ("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 0),
        ],
    };
    candidates
        .iter()
        .chain(CJK_FALLBACKS)
        .find_map(|&(path, collection_index)| {
            let data = fs::read(path).ok()?;
            let font = Font::from_bytes(
                data,
                FontSettings {
                    collection_index,
                    ..FontSettings::default()
                },
            )
            .ok()?;
            let has_glyphs = LINES
                .iter()
                .filter(|(kind, _)| *kind == script)
                .all(|(_, text)| text.chars().all(|ch| font.lookup_glyph_index(ch) != 0));
            if has_glyphs {
                println!("Font {path} (face {collection_index})");
                Some(font)
            } else {
                None
            }
        })
}

fn render_page(fonts: &[Font; 4], grey: bool) -> RgbImage {
    let mut page = RgbImage::from_fn(WIDTH, HEIGHT, |x, y| {
        let level = if grey {
            // A low-frequency gradient and repeatable small changes in exposure.
            202 + (27 * x / WIDTH + 11 * y / HEIGHT + ((x * 23 + y * 71) % 5)) as u8
        } else {
            255
        };
        Rgb([level; 3])
    });
    for (index, &(script, text)) in LINES.iter().enumerate() {
        let size = [38.0, 42.0, 46.0][index % 3];
        let baseline = (TOP + index as u32 * PITCH + 43) as i32;
        let font = &fonts[script as usize];
        let mut pen = 72.0_f32;
        let mut previous = None;
        for ch in text.chars() {
            if let Some(left) = previous {
                pen += font.horizontal_kern(left, ch, size).unwrap_or(0.0);
            }
            let (metrics, alpha) = font.rasterize(ch, size);
            let left = pen.round() as i32 + metrics.xmin;
            let top = baseline - metrics.ymin - metrics.height as i32;
            for (sample, opacity) in alpha.into_iter().enumerate() {
                let x = (left + (sample % metrics.width) as i32) as u32;
                let y = (top + (sample / metrics.width) as i32) as u32;
                let pixel = page.get_pixel_mut(x, y);
                let level = u16::from(pixel[0]) * (255 - u16::from(opacity)) / 255;
                *pixel = Rgb([level as u8; 3]);
            }
            pen += metrics.advance_width;
            previous = Some(ch);
        }
    }
    page
}

#[test]
fn ppocrv5_reads_multilingual_a4_pages() {
    let models = env::var_os("SCAN_OCR_MODELS").map_or_else(
        || PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../models/ppocrv5"),
        PathBuf::from,
    );
    if !models.exists() {
        println!(
            "Skipping PP-OCRv5 test: no model directory at {}",
            models.display()
        );
        return;
    }
    let [Some(simplified), Some(traditional), Some(japanese), Some(latin)] =
        [Simplified, Traditional, Japanese, Latin].map(find_font)
    else {
        println!("Skipping PP-OCRv5 test: system fonts lack the test glyphs");
        return;
    };
    let fonts = [simplified, traditional, japanese, latin];
    let start = Instant::now();
    let engine = OcrEngine::from_dir(&models).expect("load PP-OCRv5");
    println!("Models loaded in {:?}", start.elapsed());
    for (label, grey) in [("white", false), ("grey", true)] {
        let page = render_page(&fonts, grey);
        let (lines, timings) = engine
            .recognize_with_timings(&page, &OcrOptions::default())
            .expect("run PP-OCRv5");
        let mut rows = vec![Vec::new(); LINES.len()];
        let mut previous_row = 0;
        for line in &lines {
            let quad = line.quad;
            assert!(quad.is_convex());
            assert!(quad
                .points()
                .iter()
                .all(|p| p.x >= 0.0 && p.x < WIDTH as f32 && p.y >= 0.0 && p.y < HEIGHT as f32));
            let y = quad.points().iter().map(|p| p.y).sum::<f32>() / 4.0;
            let row = ((y - TOP as f32) / PITCH as f32).floor() as isize;
            if let Some(matches) = usize::try_from(row).ok().and_then(|i| rows.get_mut(i)) {
                assert!(row >= previous_row, "{label}: line read out of order");
                previous_row = row;
                matches.push((line.text.as_str(), line.confidence));
            } else {
                panic!("{label}: unexpected line outside rendered rows: {line:?}");
            }
        }
        let mut exact = 0;
        for (index, (&(_, expected), actual)) in LINES.iter().zip(rows).enumerate() {
            let matched = matches!(actual.as_slice(), [(text, _)] if *text == expected);
            exact += usize::from(matched);
            println!(
                "{label} {:02} {} {expected:?} -> {actual:?}",
                index + 1,
                if matched { "OK" } else { "MISS" }
            );
        }
        println!(
            "{label}: {exact}/{} exact, {} lines, detect {:?}, recognise {:?}, page {:?}",
            LINES.len(),
            lines.len(),
            timings.detect,
            timings.recognize,
            timings.detect + timings.recognize,
        );
        assert!(
            exact * 100 >= 90 * LINES.len(),
            "{label}: below 90% line accuracy"
        );
    }
}
