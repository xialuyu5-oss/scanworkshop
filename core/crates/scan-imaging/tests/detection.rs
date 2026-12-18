mod support;
use scan_imaging::*;
use support::scene;

#[test]
fn seeded_detection_accuracy() {
    let mut sum = 0.0;
    let mut good = 0;
    let mut found = 0;
    let count = 72;
    for seed in 0..count {
        let (w, h) = if seed < 48 { (640, 480) } else { (480, 640) };
        let diagonal = (w as f32).hypot(h as f32);
        let (img, truth) = scene(seed, w, h, true);
        let detection = detect_document(&img, &DetectOptions::default());
        // A miss costs one full diagonal, so rejection cannot improve the mean.
        let error = detection.map_or(1.0, |d| {
            found += 1;
            d.quad
                .points()
                .iter()
                .zip(truth.points())
                .map(|(a, b)| a.distance(&b))
                .sum::<f32>()
                / (4.0 * diagonal)
        });
        if error < 0.03 {
            good += 1;
        } else {
            println!(
                "seed {seed}: error {:.3}%, detection {detection:?}, truth {truth:?}",
                error * 100.0
            );
        }
        sum += error;
    }
    println!("{count} scenes, {found} detected, mean corner error {:.4}% of diagonal, {good}/{count} ({:.2}%) below 3%",sum*100.0/count as f32,good as f32*100.0/count as f32);
    assert!(sum / (count as f32) < 0.015 && good * 10 >= count * 9);
}

#[test]
fn no_page_and_invalid_previews() {
    let uniform = RgbImage::from_pixel(360, 240, image::Rgb([167; 3]));
    let mut rng = 719u32;
    let noise = RgbImage::from_fn(360, 240, |_, _| {
        rng ^= rng << 13;
        rng ^= rng >> 17;
        rng ^= rng << 5;
        image::Rgb([(rng >> 24) as u8; 3])
    });
    for img in [uniform, noise] {
        assert!(detect_document(&img, &DetectOptions::default()).is_none_or(|d| d.confidence < 0.3));
    }
    let opt = DetectOptions::default();
    assert!(detect_document_luma(&[0; 200], 20, 10, 19, &opt).is_none());
    assert!(detect_document_luma(&[], u32::MAX, u32::MAX, u32::MAX, &opt).is_none());
    assert!(detect_document_luma(&[], 0, 0, 0, &opt).is_none());
}

#[test]
fn printed_panel_is_not_the_page_even_with_a_hidden_corner() {
    for (desk, bow) in [(213, 0), (66, 0), (66, 10)] {
        let image = RgbImage::from_fn(360, 560, |x, y| {
            let curve = (bow as f32 * ((x as f32 - 40.0) / 280.0 * std::f32::consts::PI).sin())
                .round() as u32;
            let v = if x < 116 && y > 415 {
                151
            } else if !(40..320).contains(&x) || !(80 + curve..480 - curve).contains(&y) {
                desk
            } else if (62..298).contains(&x) && (146..349).contains(&y) {
                63
            } else if (65..291).contains(&x)
                && ((365..415).contains(&y) && y % 12 < 3 || (115..120).contains(&y))
            {
                42
            } else {
                226
            };
            image::Rgb([v; 3])
        });
        let y = image
            .as_raw()
            .iter()
            .step_by(3)
            .copied()
            .collect::<Vec<_>>();
        let options = DetectOptions::default();
        for detection in [
            detect_document(&image, &options),
            detect_document_luma(&y, 360, 560, 360, &options),
        ] {
            if bow == 0 && desk == 66 {
                assert!(detection.is_some(), "Enough straight edge remains");
            }
            if let Some(d) = detection {
                let corners = [(40., 80.), (320., 80.), (320., 480.), (40., 480.)];
                for (p, (x, y)) in d.quad.points().iter().zip(corners) {
                    assert!(
                        p.distance(&Point::new(x, y)) < 7.0,
                        "desk={desk}, bow={bow}: {d:?}"
                    );
                }
            }
        }
    }
}

#[test]
fn keep_a_dark_card_but_not_an_illustration_surrounded_by_print() {
    for printed in [false, true] {
        let image = RgbImage::from_fn(320, 480, |x, y| {
            let panel = (50..270).contains(&x) && (116..339).contains(&y);
            let line = printed && (32..288).contains(&x) && y % 13 < 3 && (55..420).contains(&y);
            image::Rgb([if panel || line { 55 } else { 238 }; 3])
        });
        let result = detect_document(&image, &DetectOptions::default());
        if printed {
            assert!(result.is_none(), "Would discard print: {result:?}");
        } else {
            assert!(result.unwrap().quad.tl.distance(&Point::new(50., 116.)) < 3.);
        }
    }
}

#[test]
fn a_rejected_illustration_can_have_a_fainter_enclosing_page() {
    let image = RgbImage::from_fn(540, 960, |x, y| {
        let value = if !(54..483).contains(&x) || !(171..784).contains(&y) {
            209
        } else if (82..458).contains(&x) && (259..568).contains(&y) {
            61
        } else if (108..414).contains(&x) && x % 19 < 14 && y == 616 {
            115
        } else {
            222
        };
        image::Rgb([value; 3])
    });
    let luma: Vec<_> = image.pixels().map(|p| p[0]).collect();
    let options = DetectOptions::default();
    for detection in [
        detect_document(&image, &options),
        detect_document_luma(&luma, 540, 960, 540, &options),
    ] {
        let result = detection.expect("four outer edges are visible");
        let corners = [(54., 171.), (483., 171.), (483., 784.), (54., 784.)];
        for (p, (x, y)) in result.quad.points().iter().zip(corners) {
            assert!(p.distance(&Point::new(x, y)) < 4., "{result:?}");
        }
    }
}

#[test]
fn a_caption_cannot_replace_an_out_of_frame_page_edge() {
    for solid in [true, false] {
        let image = RgbImage::from_fn(540, 960, |x, y| {
            let panel = (82..458).contains(&x) && (259..568).contains(&y);
            let folio = (241..250).contains(&x) && (744..753).contains(&y);
            let caption = if solid {
                (66..470).contains(&x) && (620..634).contains(&y)
            } else {
                (74..474).contains(&x) && (x - 74) % 40 < 28 && (620..628).contains(&y)
            };
            let value = if !(54..483).contains(&x) || y < 171 {
                209
            } else if panel {
                61
            } else if caption {
                68
            } else if folio {
                54
            } else {
                222
            };
            image::Rgb([value; 3])
        });
        let result = detect_document(&image, &DetectOptions::default());
        assert!(result.is_none(), "Would cut off the folio: {result:?}");
    }
}

#[test]
fn a_rule_on_plain_paper_does_not_end_the_page() {
    let options = DetectOptions::default();
    for desk in [68, 209] {
        for bottom in [784, 960] {
            for covered in [false, true] {
                let image = RgbImage::from_fn(540, 960, |x, y| {
                    let value = if covered && x < 110 && (575..810).contains(&y) {
                        147
                    } else if !(54..483).contains(&x) || !(171..bottom).contains(&y) {
                        desk
                    } else if (66..470).contains(&x) && (620..634).contains(&y)
                        || (241..250).contains(&x) && (744..753).contains(&y)
                    {
                        68
                    } else {
                        222
                    };
                    image::Rgb([value; 3])
                });
                let luma: Vec<_> = image.pixels().map(|p| p[0]).collect();
                for result in [
                    detect_document(&image, &options),
                    detect_document_luma(&luma, 540, 960, 540, &options),
                ] {
                    if bottom == 960 {
                        assert!(result.is_none(), "Missing edge: {result:?}");
                    } else if let Some(d) = result {
                        assert!((d.quad.bl.y - 784.).abs() < 5., "{d:?}");
                        assert!((d.quad.br.y - 784.).abs() < 5., "{d:?}");
                    } else {
                        assert!(covered, "Unobstructed paper on desk {desk}");
                    }
                }
            }
        }
    }
}

#[test]
fn an_isolated_caption_or_folio_outside_a_dark_panel_is_not_empty_paper() {
    for folio in [false, true] {
        let image = RgbImage::from_fn(540, 960, |x, y| {
            let panel = (82..458).contains(&x) && (259..568).contains(&y);
            let page_number = (251..258).contains(&x) && (735..745).contains(&y);
            let caption = (108..414).contains(&x) && x % 19 < 14 && y == 616;
            let value = if panel {
                61
            } else if folio && page_number {
                75
            } else if !folio && caption {
                130
            } else {
                225
            };
            image::Rgb([value; 3])
        });
        let luma: Vec<_> = image.pixels().map(|p| p[0]).collect();
        let options = DetectOptions::default();
        for detection in [
            detect_document(&image, &options),
            detect_document_luma(&luma, 540, 960, 540, &options),
        ] {
            assert!(detection.is_none(), "folio={folio}, crop={detection:?}");
        }
    }
}

#[test]
fn padded_luma_matches_rgb() {
    let (img, _) = scene(14, 641, 479, true);
    let opt = DetectOptions::default();
    let rgb = detect_document(&img, &opt).unwrap();
    let (w, h) = img.dimensions();
    let stride = w + 23;
    let mut padded = vec![253; (stride * (h - 1) + w) as usize];
    for (x, y, p) in img.enumerate_pixels() {
        let [r, g, b] = p.0.map(u32::from);
        padded[(y * stride + x) as usize] = ((54 * r + 183 * g + 19 * b) >> 8) as u8;
    }
    let luma = detect_document_luma(&padded, w, h, stride, &opt).unwrap();
    for (a, b) in rgb.quad.points().iter().zip(luma.quad.points()) {
        assert!(a.distance(&b) < 4.0);
    }
    padded.pop();
    assert!(detect_document_luma(&padded, w, h, stride, &opt).is_none());
    assert!(detect_document(
        &img,
        &DetectOptions {
            min_area_ratio: 0.95,
            ..opt
        }
    )
    .is_none());
}

#[test]
fn warp_recovers_independently_projected_page() {
    let (img, quad) = scene(9, 900, 700, false);
    let page = support::page();
    let flat = warp_perspective(
        &img,
        &quad,
        &WarpOptions {
            output_size: Some(page.dimensions()),
            max_long_edge: Some(37),
        },
    )
    .unwrap();
    let mad = page
        .as_raw()
        .iter()
        .zip(flat.as_raw())
        .map(|(&a, &b)| u64::from(a.abs_diff(b)))
        .sum::<u64>() as f64
        / page.as_raw().len() as f64;
    println!("round-trip mean absolute channel difference {mad:.3}/255");
    assert!(mad < 8.0);
}

#[test]
fn projected_rectangles_keep_their_aspect_before_rotation() {
    let image = RgbImage::new(900, 700);
    let (sy, cy) = 0.70_f64.sin_cos();
    let (sx, cx) = 0.28_f64.sin_cos();
    // Independent pinhole projection of a tilted rectangle in camera space.
    let project = |x: f64, y: f64| {
        let depth = 430.0 - sy * x + cy * sx * y;
        Point::new(
            (450.0 + 820.0 * (cy * x + sy * sx * y) / depth) as f32,
            (350.0 + 820.0 * cx * y / depth) as f32,
        )
    };
    for (w, h) in [(210.0, 297.0), (85.6, 53.98), (279.4, 215.9)] {
        let (x, y) = (w * 0.5, h * 0.5);
        let q = Quad::new(
            project(-x, -y),
            project(x, -y),
            project(x, y),
            project(-x, y),
        );
        let (ew, eh) = estimate_output_size(&q);
        assert!((f64::from(ew) / f64::from(eh) / (w / h) - 1.0).abs() > 0.02);
        for aspect in [Some(w / h), None] {
            let result = process_page_with_aspect(
                &image,
                &PageRecipe {
                    quad: Some(q),
                    rotation: Rotation::Deg90,
                    max_long_edge: Some(500),
                    ..Default::default()
                },
                aspect,
            )
            .unwrap();
            let error =
                (f64::from(result.height()) / f64::from(result.width()) / (w / h) - 1.0).abs();
            assert!(error < 0.01, "{w} × {h} lock={aspect:?} error={error}");
        }
    }
    let recipe = PageRecipe {
        max_long_edge: Some(500),
        ..Default::default()
    };
    let full = process_page_with_aspect(&image, &recipe, Some(210.0 / 297.0)).unwrap();
    assert_eq!(full.dimensions(), (354, 500));
    assert!(process_page_with_aspect(&image, &recipe, Some(f64::NAN)).is_err());
}

#[test]
#[ignore = "release-mode 12 MP performance measurement"]
fn release_12mp() {
    use std::{hint::black_box, time::Instant};
    let (img, truth) = scene(20, 4000, 3000, true);
    let measure = |name: &str, op: &mut dyn FnMut()| {
        op();
        let mut ms = std::array::from_fn::<_, 5, _>(|_| {
            let start = Instant::now();
            op();
            start.elapsed().as_secs_f64() * 1000.0
        });
        ms.sort_by(f64::total_cmp);
        println!(
            "{name}: median {:.2} ms, range {:.2}..{:.2} ms",
            ms[2], ms[0], ms[4]
        );
    };
    println!(
        "{}x{}, {} Rayon workers; 1 warmup and 5 timed calls per operation",
        img.width(),
        img.height(),
        rayon::current_num_threads()
    );
    measure("detect", &mut || {
        let d = detect_document(black_box(&img), &DetectOptions::default()).unwrap();
        assert!(d.quad.tl.distance(&truth.tl) < 60.0);
        black_box(d);
    });
    measure("warp to 4000x3000", &mut || {
        black_box(
            warp_perspective(
                &img,
                &truth,
                &WarpOptions {
                    output_size: Some((4000, 3000)),
                    ..Default::default()
                },
            )
            .unwrap(),
        );
    });
    for filter in [
        Filter::Original,
        Filter::Enhance,
        Filter::Lighten,
        Filter::Grayscale,
        Filter::BlackWhite,
    ] {
        measure(&format!("{filter:?}"), &mut || {
            black_box(enhance(
                &img,
                &EnhanceOptions {
                    filter,
                    ..Default::default()
                },
            ));
        });
    }
}
