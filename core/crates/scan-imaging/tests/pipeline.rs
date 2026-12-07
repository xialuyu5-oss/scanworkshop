use image::{DynamicImage, ImageFormat, Rgb};
use scan_imaging::*;
use std::{fs, io::Cursor};

fn gradient(w: u32, h: u32) -> RgbImage {
    RgbImage::from_fn(w, h, |x, y| {
        Rgb([(x * 2) as u8, (y * 3) as u8, (x + y) as u8])
    })
}

#[test]
fn all_codecs_and_path_helpers() {
    let img = gradient(107, 66);
    assert_eq!(decode_image(&encode_png(&img).unwrap()).unwrap(), img);
    for format in [ImageFormat::WebP, ImageFormat::Bmp, ImageFormat::Tiff] {
        let mut bytes = Cursor::new(Vec::new());
        DynamicImage::ImageRgb8(img.clone())
            .write_to(&mut bytes, format)
            .unwrap();
        assert_eq!(decode_image(bytes.get_ref()).unwrap(), img);
    }
    let bytes = encode_jpeg(&img, 94).unwrap();
    let decoded = decode_image(&bytes).unwrap();
    assert_eq!(decoded.dimensions(), img.dimensions());
    let mae = decoded
        .as_raw()
        .iter()
        .zip(img.as_raw())
        .map(|(a, b)| u64::from(a.abs_diff(*b)))
        .sum::<u64>();
    assert!(mae < 2 * img.as_raw().len() as u64);

    let file = std::env::temp_dir().join(format!(
        "scan-imaging-codec-roundtrip-{}.jpg",
        std::process::id()
    ));
    save_jpeg(&img, &file, 94).unwrap();
    assert_eq!(load_image(&file).unwrap(), decoded);
    fs::remove_file(&file).unwrap();
    assert!(matches!(load_image(&file), Err(ImagingError::Io(_))));

    let png_file = std::env::temp_dir().join(format!(
        "scan-imaging-codec-roundtrip-{}.png",
        std::process::id()
    ));
    save_png(&img, &png_file).unwrap();
    assert_eq!(load_image(&png_file).unwrap(), img);
    fs::remove_file(&png_file).unwrap();
}

#[test]
fn decodes_static_transparent_and_animated_gif() {
    // 1. Static GIF encoded through image crate.
    let solid = RgbImage::from_pixel(16, 12, Rgb([40, 120, 200]));
    let mut static_gif = Cursor::new(Vec::new());
    DynamicImage::ImageRgb8(solid.clone())
        .write_to(&mut static_gif, ImageFormat::Gif)
        .unwrap();
    let decoded_static = decode_image(static_gif.get_ref()).unwrap();
    assert_eq!(decoded_static.dimensions(), (16, 12));
    assert_eq!(*decoded_static.get_pixel(8, 6), Rgb([40, 120, 200]));

    // 2. Transparent GIF (2x1: left pixel transparent, right pixel solid red).
    let mut transparent_gif = Vec::new();
    {
        use image::codecs::gif::GifEncoder;
        use image::{Frame, Rgba, RgbaImage};
        let mut rgba = RgbaImage::from_pixel(2, 1, Rgba([0, 0, 0, 0]));
        rgba.put_pixel(1, 0, Rgba([0xE0, 0x20, 0x10, 255]));
        let mut encoder = GifEncoder::new(&mut transparent_gif);
        encoder.encode_frame(Frame::new(rgba)).unwrap();
    }
    let decoded_transparent = decode_image(&transparent_gif).unwrap();
    assert_eq!(decoded_transparent.dimensions(), (2, 1));
    assert_eq!(*decoded_transparent.get_pixel(0, 0), Rgb([255, 255, 255]));
    assert_eq!(
        *decoded_transparent.get_pixel(1, 0),
        Rgb([0xE0, 0x20, 0x10])
    );

    // 3. Multi-frame animated GIF: decodes the first frame cleanly.
    let mut anim_bytes = Vec::new();
    {
        use image::codecs::gif::GifEncoder;
        use image::{Frame, Rgba, RgbaImage};
        let mut encoder = GifEncoder::new(&mut anim_bytes);
        let frame1 = Frame::new(RgbaImage::from_pixel(4, 3, Rgba([10, 180, 60, 255])));
        let frame2 = Frame::new(RgbaImage::from_pixel(4, 3, Rgba([200, 30, 30, 255])));
        encoder.encode_frames([frame1, frame2]).unwrap();
    }
    let decoded_anim = decode_image(&anim_bytes).unwrap();
    assert_eq!(decoded_anim.dimensions(), (4, 3));
    assert_eq!(*decoded_anim.get_pixel(2, 1), Rgb([10, 180, 60]));
}

#[test]
fn transparent_png_composites_onto_white_and_heic_is_rejected() {
    use image::{Rgba, RgbaImage};
    let mut rgba = RgbaImage::from_pixel(4, 2, Rgba([0, 0, 0, 0]));
    rgba.put_pixel(1, 0, Rgba([0, 0, 0, 255]));
    rgba.put_pixel(2, 0, Rgba([100, 50, 0, 128]));
    let mut png_bytes = Cursor::new(Vec::new());
    DynamicImage::ImageRgba8(rgba)
        .write_to(&mut png_bytes, ImageFormat::Png)
        .unwrap();
    let decoded = decode_image(png_bytes.get_ref()).unwrap();
    assert_eq!(*decoded.get_pixel(0, 0), Rgb([255, 255, 255]));
    assert_eq!(*decoded.get_pixel(1, 0), Rgb([0, 0, 0]));
    // Semi-transparent pixel blends roughly halfway toward white.
    assert!(decoded.get_pixel(2, 0)[0] > 160 && decoded.get_pixel(2, 0)[0] < 190);

    // ISO BMFF HEIC header must fail cleanly with Decode error.
    let heic_stub = b"\x00\x00\x00\x18ftypheic\x00\x00\x00\x00mif1heic";
    assert!(matches!(
        decode_image(heic_stub),
        Err(ImagingError::Decode(_))
    ));
}

#[test]
fn exif_orientation_on_jpeg() {
    let bytes = encode_jpeg(&gradient(84, 53), 96).unwrap();
    let raw = decode_image(&bytes).unwrap();
    for tag in 1u8..=8 {
        // APP1 payload with a little-endian TIFF IFD and one SHORT orientation entry.
        let mut payload =
            b"Exif\0\0II\x2a\x00\x08\x00\x00\x00\x01\x00\x12\x01\x03\x00\x01\x00\x00\x00".to_vec();
        payload.extend([tag, 0, 0, 0, 0, 0, 0, 0]);
        let mut tagged = bytes[..2].to_vec();
        tagged.extend([0xff, 0xe1]);
        tagged.extend(((payload.len() + 2) as u16).to_be_bytes());
        tagged.extend(payload);
        tagged.extend(&bytes[2..]);
        let upright = decode_image(&tagged).unwrap();
        let (w, h) = raw.dimensions();
        assert_eq!(upright.dimensions(), if tag < 5 { (w, h) } else { (h, w) });
        for (x, y, p) in raw.enumerate_pixels() {
            let (ox, oy) = match tag {
                1 => (x, y),
                2 => (w - 1 - x, y),
                3 => (w - 1 - x, h - 1 - y),
                4 => (x, h - 1 - y),
                5 => (y, x),
                6 => (h - 1 - y, x),
                7 => (h - 1 - y, w - 1 - x),
                _ => (y, w - 1 - x),
            };
            assert_eq!(upright.get_pixel(ox, oy), p, "orientation {tag}");
        }
    }
}

#[test]
fn geometry_corners_limits_and_errors() {
    let img = gradient(120, 81);
    let q = Quad::new(
        Point::new(7.0, 3.0),
        Point::new(113.0, 12.0),
        Point::new(91.0, 75.0),
        Point::new(13.0, 65.0),
    );
    let out = warp_perspective(
        &img,
        &q,
        &WarpOptions {
            output_size: Some((42, 37)),
            ..Default::default()
        },
    )
    .unwrap();
    for ((x, y), p) in [(0, 0), (41, 0), (41, 36), (0, 36)]
        .into_iter()
        .zip(q.points())
    {
        assert_eq!(out.get_pixel(x, y), img.get_pixel(p.x as u32, p.y as u32));
    }
    assert_eq!(estimate_output_size(&Quad::full(100, 60)), (100, 60));
    let cap = WarpOptions {
        max_long_edge: Some(40),
        ..Default::default()
    };
    let small = warp_perspective(&img, &Quad::full(100, 60), &cap).unwrap();
    assert_eq!(small.dimensions(), (40, 24));
    for size in [(1, 1), (1, 8), (8, 1)] {
        let out = warp_perspective(
            &img,
            &q,
            &WarpOptions {
                output_size: Some(size),
                ..cap
            },
        )
        .unwrap();
        assert_eq!(out.dimensions(), size);
    }
    for quad in [
        Quad::full(0, 20),
        Quad::new(q.tl, q.br, q.tr, q.bl),
        Quad {
            tr: Point::new(f32::NAN, 0.0),
            ..q
        },
    ] {
        assert!(matches!(
            warp_perspective(&img, &quad, &cap),
            Err(ImagingError::InvalidInput(_))
        ));
    }
    for size in [(0, 20), (u32::MAX, u32::MAX)] {
        assert!(warp_perspective(
            &img,
            &q,
            &WarpOptions {
                output_size: Some(size),
                ..cap
            }
        )
        .is_err());
    }
    for data in [&[][..], b"invalid photo", &[0xff, 0xd8, 0xff, 0xe1, 0, 0]] {
        assert!(matches!(decode_image(data), Err(ImagingError::Decode(_))));
    }
    for quality in [0, 101, 255] {
        assert!(encode_jpeg(&img, quality).is_err());
    }
    let empty = RgbImage::new(0, 0);
    assert!(encode_jpeg(&empty, 90).is_err() && encode_png(&empty).is_err());
    assert!(warp_perspective(&empty, &q, &cap).is_err());
}

#[test]
fn rotation_scaling_and_recipe_order() {
    let img = gradient(67, 42);
    for (rot, target, anchor) in [
        (Rotation::Deg0, (67, 42), (0, 0)),
        (Rotation::Deg90, (42, 67), (41, 0)),
        (Rotation::Deg180, (67, 42), (66, 41)),
        (Rotation::Deg270, (42, 67), (0, 66)),
    ] {
        let turned = rotate(&img, rot);
        assert_eq!(turned.dimensions(), target);
        assert_eq!(turned.get_pixel(anchor.0, anchor.1), img.get_pixel(0, 0));
    }
    assert_eq!(resize_to_fit(&img, 90), img);
    assert_eq!(resize_to_fit(&img, 32).dimensions(), (32, 20));
    let options = EnhanceOptions {
        filter: Filter::Grayscale,
        ..Default::default()
    };
    let quad = Quad::new(
        Point::new(2.0, 3.0),
        Point::new(63.0, 1.0),
        Point::new(57.0, 38.0),
        Point::new(4.0, 40.0),
    );
    let recipe = PageRecipe {
        quad: Some(quad),
        rotation: Rotation::Deg270,
        max_long_edge: Some(39),
        enhance: options,
    };
    let warped = warp_perspective(
        &img,
        &quad,
        &WarpOptions {
            max_long_edge: Some(39),
            output_size: None,
        },
    )
    .unwrap();
    assert_eq!(
        process_page(&img, &recipe).unwrap(),
        enhance(&rotate(&warped, Rotation::Deg270), &options)
    );
    let whole = process_page(
        &img,
        &PageRecipe {
            quad: None,
            ..recipe
        },
    )
    .unwrap();
    assert_eq!(
        whole,
        enhance(
            &rotate(&resize_to_fit(&img, 39), Rotation::Deg270),
            &options
        )
    );
}

#[test]
fn filters_preserve_ink_color_and_background() {
    let (w, h) = (480, 320);
    let img = RgbImage::from_fn(w, h, |x, y| {
        let light = 0.38 + 0.62 * x as f32 / (w - 1) as f32;
        let color = if (130..360).contains(&x) && (182..275).contains(&y) {
            [62, 62, 62]
        } else if (90..145).contains(&x) && (41..96).contains(&y) {
            [188, 44, 36]
        } else if (20..460).contains(&x) && y % 24 == 12 {
            [54, 54, 54]
        } else {
            [245, 243, 238]
        };
        Rgb(color.map(|n| (n as f32 * light).round() as u8))
    });
    for filter in [
        Filter::Original,
        Filter::Enhance,
        Filter::Lighten,
        Filter::Grayscale,
        Filter::BlackWhite,
    ] {
        let out = enhance(
            &img,
            &EnhanceOptions {
                filter,
                ..Default::default()
            },
        );
        assert_eq!(out.dimensions(), img.dimensions());
        if filter == Filter::Original {
            assert_eq!(img, out);
            continue;
        }
        let sample = out.get_pixel(105, 59).0;
        let mut paper = Vec::new();
        for (x, y, p) in out.enumerate_pixels() {
            if filter == Filter::Grayscale || filter == Filter::BlackWhite {
                assert!(p[0] == p[1] && p[1] == p[2]);
            }
            if filter == Filter::BlackWhite {
                assert!(p[0] == 0 || p[0] == 255);
                if (130..360).contains(&x) && (182..275).contains(&y)
                    || y % 24 == 12 && (150..450).contains(&x)
                {
                    assert_eq!(p[0], 0);
                }
            }
            let ink = (130..360).contains(&x) && (182..275).contains(&y)
                || (90..145).contains(&x) && (41..96).contains(&y)
                || (20..460).contains(&x) && y % 24 == 12;
            if !ink {
                if filter == Filter::BlackWhite {
                    assert_eq!(p[0], 255);
                }
                paper.push(f32::from(p[1]));
            }
        }
        let mean = paper.iter().sum::<f32>() / paper.len() as f32;
        let sd =
            (paper.iter().map(|v| (v - mean).powi(2)).sum::<f32>() / paper.len() as f32).sqrt();
        if matches!(filter, Filter::Enhance | Filter::Grayscale) {
            assert!(mean > 235.0 && sd < 10.0, "{filter:?}: mean={mean} sd={sd}");
            // Paper immediately beside a thin stroke should look like the surrounding paper.
            assert!(out.get_pixel(200, 35)[1].abs_diff(out.get_pixel(200, 31)[1]) < 5);
        }
        if filter == Filter::Enhance {
            assert!(sample[0] > sample[1] + 80 && sample[0] < 250);
        }
        if filter == Filter::Lighten {
            let lifted = out.get_pixel(20, 20)[0];
            assert!(lifted > img.get_pixel(20, 20)[0] && lifted < 230);
        }
    }
}

#[test]
fn manual_tone_and_sharpen() {
    let img = RgbImage::from_fn(17, 17, |x, _| Rgb([if x < 8 { 90 } else { 160 }; 3]));
    let apply = |brightness, contrast, sharpen| {
        enhance(
            &img,
            &EnhanceOptions {
                filter: Filter::Original,
                brightness,
                contrast,
                sharpen,
            },
        )
    };
    assert!(apply(0.2, 0.0, 0.0).get_pixel(5, 5)[0] > 90);
    let contrast = apply(0.0, 0.5, 0.0);
    assert!(contrast.get_pixel(5, 5)[0] < 90 && contrast.get_pixel(9, 5)[0] > 160);
    let sharp = apply(0.0, 0.0, 1.0);
    assert!(sharp.get_pixel(7, 7)[0] < 90 && sharp.get_pixel(8, 7)[0] > 160);
    assert_eq!(sharp.get_pixel(3, 3)[0], 90);
}

#[test]
fn filled_header_touching_frame_stays_solid() {
    let img = RgbImage::from_fn(480, 320, |x, y| {
        let tone = if y < 105 {
            56 + (x * 13 + y * 7) % 9
        } else {
            235
        };
        Rgb([tone as u8; 3])
    });
    let bw = enhance(
        &img,
        &EnhanceOptions {
            filter: Filter::BlackWhite,
            ..Default::default()
        },
    );
    for (_, y, p) in bw.enumerate_pixels() {
        assert_eq!(p.0, [if y < 105 { 0 } else { 255 }; 3]);
    }
}

#[test]
fn saturated_photo_retains_tonal_detail() {
    // Two exposures of the same hue must remain distinct even in a colour-only crop.
    let photo = RgbImage::from_fn(180, 90, |x, _| {
        if x < 90 {
            Rgb([112, 55, 40])
        } else {
            Rgb([174, 85, 62])
        }
    });
    let enhanced = enhance(&photo, &EnhanceOptions::default());
    assert_eq!(enhanced.get_pixel(44, 45)[0], 112);
    assert_eq!(enhanced.get_pixel(135, 45)[0], 174);
}

#[test]
fn unused_backing_bytes_are_outside_the_image() {
    let img = RgbImage::from_raw(9, 7, vec![145; 9 * 7 * 3 + 100]).unwrap();
    let plain = RgbImage::from_pixel(9, 7, Rgb([145; 3]));
    assert_eq!(decode_image(&encode_png(&img).unwrap()).unwrap(), plain);
    let opts = EnhanceOptions {
        sharpen: 1.0,
        ..Default::default()
    };
    assert!(enhance(&img, &opts)
        .pixels()
        .eq(enhance(&plain, &opts).pixels()));
}
