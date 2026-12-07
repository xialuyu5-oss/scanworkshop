# Spec: `scan-ocr` (starts as a feasibility spike)

On-device text recognition for Chinese (simplified + traditional), Japanese and
English with the PP-OCRv5 *mobile* models (Apache-2.0, PaddlePaddle), which
are already downloaded:

```
core/models/ppocrv5/det/inference.onnx   4.8 MB  text detection (DBNet)
core/models/ppocrv5/det/inference.yml            pre/post-processing parameters
core/models/ppocrv5/rec/inference.onnx  16.5 MB  text-line recognition (CTC)
core/models/ppocrv5/rec/inference.yml            parameters + character dictionary (PostProcess.character_dict)
```

## The question the spike must answer

Can both models run correctly and fast enough on a **pure-Rust** ONNX runtime,
so the whole OCR engine cross-compiles to iOS/Android/desktop with plain
`cargo build` and no C++ runtime to ship?

Try in this order and stop at the first that works well:

1. `rten` (MIT OR Apache-2.0) — loads `.onnx` directly in recent versions; it was built for an OCR engine.
2. `tract-onnx` (MIT OR Apache-2.0).
3. If neither works: do not add ONNX Runtime. Document exactly which operator
   or shape issue blocks each runtime (model node name, op type, error text)
   and what the cheapest fix would be (model re-export with fixed shapes,
   `onnxsim`, upstream patch). That report is then the deliverable.

Verify licences of whatever you add, including transitive crates.

## Public API (exact)

```rust
pub use scan_types::{Point, Quad, TextLine};
pub use image::RgbImage;

#[derive(Debug, thiserror::Error)]
pub enum OcrError {
    #[error("cannot load model: {0}")]   Model(String),
    #[error("inference failed: {0}")]    Inference(String),
    #[error("invalid input: {0}")]       InvalidInput(String),
    #[error(transparent)]                Io(#[from] std::io::Error),
}
pub type Result<T> = std::result::Result<T, OcrError>;

#[derive(Debug, Clone)]
pub struct OcrOptions {
    /// Long edge the page is resized to before detection (multiple of 32). Default 960.
    pub det_long_edge: u32,
    /// DB binarisation threshold. Default 0.3.
    pub det_threshold: f32,
    /// Minimum mean score inside a box. Default 0.6.
    pub box_threshold: f32,
    /// Box expansion ratio. Default 1.5.
    pub unclip_ratio: f32,
    /// Lines recognised with lower confidence are dropped. Default 0.5.
    pub min_confidence: f32,
}
impl Default for OcrOptions { .. }

/// Loaded models. Loading is expensive (do it once); `recognize` is `&self`
/// and safe to call from several threads.
pub struct OcrEngine { .. }

impl OcrEngine {
    /// `rec_dict` is the character list in model order, without the CTC blank.
    pub fn from_bytes(det_model: &[u8], rec_model: &[u8], rec_dict: Vec<String>) -> Result<Self>;
    /// Reads `det/inference.onnx`, `rec/inference.onnx` and the dictionary
    /// inside `rec/inference.yml` from a models directory laid out as above.
    pub fn from_dir(models_dir: &std::path::Path) -> Result<Self>;
    /// Detects and recognises all text lines. Lines are returned in reading
    /// order (top to bottom, then left to right), quads in pixel coordinates
    /// of `image`.
    pub fn recognize(&self, image: &RgbImage, options: &OcrOptions) -> Result<Vec<TextLine>>;
}
```

## Pipeline (standard PP-OCR, reimplement from the public description)

- Detection: resize keeping aspect so the long edge is `det_long_edge` and
  both sides are multiples of 32; normalise with ImageNet mean/std (see
  `det/inference.yml`); NCHW float32; output is a probability map. Threshold,
  find contours, minimum-area rectangle per contour, score = mean probability
  inside, drop low scores and tiny boxes, expand ("unclip") by
  `area * unclip_ratio / perimeter`, scale back to the input image.
- Recognition: crop each box with a perspective warp to height 48 keeping the
  aspect ratio (rotate tall crops by 90 degrees), normalise `(x/255 - 0.5)/0.5`,
  batch or loop, greedy CTC decode: index 0 is blank, then the dictionary, then
  a trailing space character (check the yml: `use_space_char`). Confidence is
  the mean of the kept characters' probabilities.
- The text-line orientation classifier is skipped in v0.1.

## Tests and measurements

- Unit tests without models: CTC decoding, box ordering, unclip geometry, dictionary parsing.
- Model tests (skip with a printed notice when `core/models/ppocrv5` is absent;
  path can be overridden with `SCAN_OCR_MODELS`): render known text to images
  (Chinese, Japanese, English, digits, mixed; several sizes; black on white and
  a grey photo-like background) and require exact match on at least 90 % of
  lines, printing the per-line results. To draw text use a system font found at
  run time (Windows: `C:\Windows\Fonts\msyh.ttc`, `meiryo.ttc`, `arial.ttf`;
  macOS/Linux equivalents) through a permissively licensed dev-dependency, and
  skip if no font is available. Do not commit fonts.
- `examples/ocr_demo.rs`: `cargo run --release --example ocr_demo -- <image>`
  prints lines with confidence and the time for load / detect / recognise.
- Report: which runtime, load time, time per A4-like page (about 30 lines) in
  release mode on this machine, peak memory if you can measure it, size the
  runtime adds to a release binary, accuracy numbers, and every problem you hit.
