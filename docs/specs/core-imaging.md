# Spec: `scan-imaging`

Pure-Rust image pipeline of the scanner: decode a photo, find the document in
it, flatten it, make it look like a scan. Runs on phones, so speed and memory
matter. No C/C++ dependencies (the crate must cross-compile to iOS and Android
with plain `cargo build`).

Suggested dependencies (all MIT/Apache-2.0): `image` (only the `jpeg`, `png`,
`webp`, `bmp`, `tiff` features), `imageproc`, `rayon`, `kamadak-exif`
(BSD-2-Clause), `thiserror`. Check versions and licences yourself.

## Public API (exact)

```rust
pub use scan_types::{Point, Quad};
pub use image::RgbImage;

#[derive(Debug, thiserror::Error)]
pub enum ImagingError {
    #[error("cannot decode image: {0}")]   Decode(String),
    #[error("cannot encode image: {0}")]   Encode(String),
    #[error("invalid input: {0}")]         InvalidInput(String),
    #[error(transparent)]                  Io(#[from] std::io::Error),
}
pub type Result<T> = std::result::Result<T, ImagingError>;

// ---- codec ----------------------------------------------------------------
/// Decodes JPEG/PNG/WebP/BMP/TIFF to RGB8 and applies the EXIF orientation.
pub fn decode_image(bytes: &[u8]) -> Result<RgbImage>;
pub fn load_image(path: &std::path::Path) -> Result<RgbImage>;
/// `quality` is 1..=100.
pub fn encode_jpeg(image: &RgbImage, quality: u8) -> Result<Vec<u8>>;
pub fn encode_png(image: &RgbImage) -> Result<Vec<u8>>;
pub fn save_jpeg(image: &RgbImage, path: &std::path::Path, quality: u8) -> Result<()>;

// ---- detection ------------------------------------------------------------
#[derive(Debug, Clone)]
pub struct DetectOptions {
    /// Long edge of the downscaled working image. Default 512.
    pub working_long_edge: u32,
    /// Smallest accepted document area as a fraction of the image. Default 0.10.
    pub min_area_ratio: f32,
}
impl Default for DetectOptions { .. }

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Detection {
    /// Document outline in pixel coordinates of the *input* image.
    pub quad: Quad,
    /// 0.0..=1.0; how sure the detector is that this is the page outline.
    pub confidence: f32,
}

/// Finds the outline of a paper document photographed on a contrasting surface.
/// Returns `None` when no plausible page is found.
pub fn detect_document(image: &RgbImage, options: &DetectOptions) -> Option<Detection>;

/// Same, on an 8-bit luma plane as delivered by camera preview streams
/// (`row_stride >= width`; rows may be padded). Used ~5-10 times per second.
pub fn detect_document_luma(
    luma: &[u8], width: u32, height: u32, row_stride: u32, options: &DetectOptions,
) -> Option<Detection>;

// ---- geometry -------------------------------------------------------------
#[derive(Debug, Clone, Default)]
pub struct WarpOptions {
    /// Caps the long edge of the output. `None` keeps the estimated size.
    pub max_long_edge: Option<u32>,
    /// Forces an exact output size (wins over `max_long_edge`).
    pub output_size: Option<(u32, u32)>,
}

/// Size of the flattened page estimated from the quad's edge lengths.
pub fn estimate_output_size(quad: &Quad) -> (u32, u32);

/// Perspective-corrects the region inside `quad` to an upright rectangle
/// (bilinear sampling). Errors on a non-convex or degenerate quad.
pub fn warp_perspective(image: &RgbImage, quad: &Quad, options: &WarpOptions) -> Result<RgbImage>;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Rotation { #[default] Deg0, Deg90, Deg180, Deg270 }   // clockwise
pub fn rotate(image: &RgbImage, rotation: Rotation) -> RgbImage;
/// Downscales so the long edge is at most `max_long_edge` (never upscales).
pub fn resize_to_fit(image: &RgbImage, max_long_edge: u32) -> RgbImage;

// ---- enhancement ----------------------------------------------------------
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Filter {
    /// Untouched.
    Original,
    /// "Magic colour": removes shadows / uneven lighting, turns the paper
    /// white, keeps and slightly boosts colours (stamps, highlighter, photos).
    #[default] Enhance,
    /// Gentle version of Enhance: lifts brightness, keeps the paper tone.
    Lighten,
    /// Shadow-free greyscale.
    Grayscale,
    /// Crisp black text on pure white (adaptive threshold, robust to shadows).
    BlackWhite,
}

#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct EnhanceOptions {
    pub filter: Filter,
    /// -1.0..=1.0, 0 = unchanged. Applied after the filter.
    pub brightness: f32,
    /// -1.0..=1.0, 0 = unchanged.
    pub contrast: f32,
    /// 0.0..=1.0 unsharp-mask strength.
    pub sharpen: f32,
}
pub fn enhance(image: &RgbImage, options: &EnhanceOptions) -> RgbImage;

// ---- one-call page pipeline -------------------------------------------------
#[derive(Debug, Clone, Default)]
pub struct PageRecipe {
    /// `None` = use the whole image.
    pub quad: Option<Quad>,
    pub rotation: Rotation,
    pub enhance: EnhanceOptions,
    pub max_long_edge: Option<u32>,
}
/// warp -> rotate -> enhance. This is what the app calls for every page.
pub fn process_page(image: &RgbImage, recipe: &PageRecipe) -> Result<RgbImage>;
```

## Behaviour requirements

Detection (classical computer vision; a learned model may replace it later behind the same API):

- Work on a downscaled grey image. A robust recipe: blur, edge map (Canny and/or
  morphological gradient; consider running it per colour channel or on a
  saturation/value plane too, because white paper on a light wooden desk has
  weak luma edges), close small gaps, find contours, approximate to polygons /
  convex hull, keep convex four-corner candidates, score them (area, how well
  the outline follows edges, rectangularity, not hugging the whole frame), pick
  the best. Fall back to line detection (Hough) + intersection when contours
  fail because one edge is partly hidden. Use whatever works best; measure it.
- Returned corners are ordered with `Quad::from_unordered` and refined at full
  resolution if that is cheap.
- A page that fills almost the whole frame, a page on a busy background, a page
  with a hard shadow across it and a tilted page (up to 35 degrees) must be found.
- A photo with no page (uniform or random texture) returns `None` or a
  confidence below 0.3.

Warp: explicit output dimensions take precedence. The optional pre-rotation
width/height ratio in `warp_perspective_with_aspect` and
`process_page_with_aspect` locks a known paper shape, keeping the estimated
long edge subject to its cap. Automatic sizing estimates the ratio from the
two vanishing directions assuming centred principal point and square pixels.
Nearly parallel directions or implausible focal lengths fall back to opposing
edge lengths. Sampling must be exact at the
corners (a point at a quad corner maps to the output corner within 1 px).

To replay the 24 generated camera scenes, build the desktop bridge and set
`SCANWORKSHOP_TEST_LIB` to its absolute path. From `app/` run
`flutter test --no-pub test_native/crop_aspect_test.dart`. The suite reads
`../.agent-logs/eval` or `SCANWORKSHOP_EVAL_DIR`, detects the page corners,
then rectifies in both modes and compares the result with the original aspect.
The known-size test uses A4 for documents and the generated dimensions for receipts.

Filters:

- `Enhance` and `Grayscale` estimate the paper background (e.g. large-kernel
  max/median/morphological closing on a downscaled copy, upsampled smoothly) and
  divide it out, so a page lit from one side comes out evenly white. No halos
  around text, no blown-out coloured areas.
- `BlackWhite` output contains only values 0 and 255 (still an `RgbImage`),
  thin strokes survive, large dark areas (photos, filled table headers) do not
  turn into noise outlines.
- Every filter keeps the image size.

Performance targets (release build, desktop class machine, 12 MP input):
`detect_document` under 80 ms, `warp_perspective` under 500 ms, each filter
under 700 ms. Use `rayon`. Report measured numbers.

## Tests you must write

Synthetic scenes generated in code (a helper that renders a "page" with dark
text-like strokes, warps it onto a textured background with a random
homography, adds illumination gradient / shadow / noise), then:

1. Detection accuracy: over at least 40 seeded scenes covering the cases above,
   mean corner error under 1.5 % of the image diagonal and at least 90 % of
   scenes under 3 %. Print the numbers in the test output.
2. No-page scenes are rejected.
3. `detect_document_luma` agrees with `detect_document` and handles padded stride.
4. Warp round trip: warp a scene by its ground-truth quad and compare with the
   original page (mean absolute difference small); corner exactness.
5. Filters: properties listed above, checked numerically (e.g. after `Enhance`
   on a page with a strong illumination gradient the paper pixels have mean
   above 235 and standard deviation below 10; `BlackWhite` histogram is {0,255}).
6. Codec round trips, EXIF orientation (build a JPEG with an orientation tag in
   the test), `rotate`, `resize_to_fit`, error paths (empty input, garbage bytes,
   degenerate quad).

Also add `examples/scan_demo.rs`:
`cargo run --release --example scan_demo -- <photo> <out.jpg> [filter]`
prints the detection and timings and writes the processed page. It is used for
manual checks on real photos.
