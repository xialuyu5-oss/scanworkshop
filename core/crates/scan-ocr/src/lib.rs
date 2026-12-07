//! Offline document OCR with the PP-OCRv5 mobile models.

mod detect;
mod reading_order;
mod recognize;

use std::{
    fs,
    path::Path,
    time::{Duration, Instant},
};

pub use image::RgbImage;
pub use reading_order::sort_reading_order;
use rten::Model;
pub use scan_types::{Point, Quad, TextLine};
use yaml_rust2::{Yaml, YamlLoader};

/// Failure to load or run the OCR pipeline.
#[derive(Debug, thiserror::Error)]
pub enum OcrError {
    /// A model or its character dictionary is invalid.
    #[error("cannot load model: {0}")]
    Model(String),
    /// A model failed to run or returned an unexpected tensor.
    #[error("inference failed: {0}")]
    Inference(String),
    /// The input image or options are invalid.
    #[error("invalid input: {0}")]
    InvalidInput(String),
    /// A requested model file could not be read.
    #[error(transparent)]
    Io(#[from] std::io::Error),
}

/// Result of an OCR operation.
pub type Result<T> = std::result::Result<T, OcrError>;

/// Detection and recognition thresholds for one document.
#[derive(Debug, Clone)]
pub struct OcrOptions {
    /// Long edge the page is resized to before detection, in multiples of 32. Default 960.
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

impl Default for OcrOptions {
    fn default() -> Self {
        Self {
            det_long_edge: 960,
            det_threshold: 0.3,
            box_threshold: 0.6,
            unclip_ratio: 1.5,
            min_confidence: 0.5,
        }
    }
}

/// Elapsed times for the two stages of document OCR.
#[derive(Debug, Clone, Copy)]
pub struct OcrTimings {
    /// Resizing, detector inference and box extraction.
    pub detect: Duration,
    /// Line warping, recognizer inference and decoding.
    pub recognize: Duration,
}

/// Loaded OCR models. Reuse one engine across images and threads.
pub struct OcrEngine {
    detector: Model,
    recognizer: Model,
    dictionary: Vec<String>,
}

impl OcrEngine {
    /// Loads embedded-weight ONNX models and the ordered dictionary without the CTC blank.
    /// Adds the trailing PP-OCRv5 space class if the dictionary omits it.
    pub fn from_bytes(det_model: &[u8], rec_model: &[u8], rec_dict: Vec<String>) -> Result<Self> {
        Self::load(det_model.to_vec(), rec_model.to_vec(), rec_dict, true)
    }

    /// Reads `det/inference.onnx`, `rec/inference.onnx` and `rec/inference.yml`.
    pub fn from_dir(models_dir: &Path) -> Result<Self> {
        let config = fs::read_to_string(models_dir.join("rec/inference.yml"))?;
        let (dictionary, use_space) = parse_dictionary(&config)?;
        Self::load(
            fs::read(models_dir.join("det/inference.onnx"))?,
            fs::read(models_dir.join("rec/inference.onnx"))?,
            dictionary,
            use_space,
        )
    }

    fn load(
        det: Vec<u8>,
        rec: Vec<u8>,
        mut dictionary: Vec<String>,
        use_space: bool,
    ) -> Result<Self> {
        if dictionary.is_empty() || dictionary.iter().any(String::is_empty) {
            return Err(OcrError::Model(
                "expected nonempty dictionary entries".into(),
            ));
        }
        if use_space && dictionary.last().is_none_or(|symbol| symbol != " ") {
            dictionary.push(" ".into());
        }
        let detector =
            Model::load(det).map_err(|err| OcrError::Model(format!("detector: {err}")))?;
        let recognizer =
            Model::load(rec).map_err(|err| OcrError::Model(format!("recognizer: {err}")))?;
        Ok(Self {
            detector,
            recognizer,
            dictionary,
        })
    }

    /// Returns recognised text lines in reading order, with quads in image pixels.
    pub fn recognize(&self, image: &RgbImage, options: &OcrOptions) -> Result<Vec<TextLine>> {
        self.recognize_with_timings(image, options)
            .map(|(lines, _)| lines)
    }

    /// Recognises text lines and returns elapsed time for each OCR stage.
    pub fn recognize_with_timings(
        &self,
        image: &RgbImage,
        options: &OcrOptions,
    ) -> Result<(Vec<TextLine>, OcrTimings)> {
        validate_input(image, options)?;
        let start = Instant::now();
        let boxes = detect::detect(&self.detector, image, options)?;
        let detect = start.elapsed();

        let start = Instant::now();
        let mut lines = Vec::with_capacity(boxes.len());
        for quad in boxes {
            let (text, confidence) =
                recognize::recognize(&self.recognizer, image, quad, &self.dictionary)?;
            if !text.is_empty() && confidence >= options.min_confidence {
                lines.push(TextLine {
                    text,
                    quad,
                    confidence,
                });
            }
        }
        reading_order::sort_reading_order(&mut lines);
        Ok((
            lines,
            OcrTimings {
                detect,
                recognize: start.elapsed(),
            },
        ))
    }
}

fn validate_input(image: &RgbImage, options: &OcrOptions) -> Result<()> {
    if image.width() == 0 || image.height() == 0 {
        return Err(OcrError::InvalidInput(
            "image dimensions must be nonzero".into(),
        ));
    }
    let edge = options.det_long_edge;
    // The contour finder uses signed 32-bit coordinates and a one-pixel border.
    if edge == 0 || !edge.is_multiple_of(32) || edge > (i32::MAX - 2) as u32 {
        return Err(OcrError::InvalidInput(
            "det_long_edge must be a positive multiple of 32 within the image coordinate range"
                .into(),
        ));
    }
    let thresholds = [
        ("det_threshold", options.det_threshold),
        ("box_threshold", options.box_threshold),
        ("min_confidence", options.min_confidence),
    ];
    for (name, value) in thresholds {
        if !(0.0..=1.0).contains(&value) {
            return Err(OcrError::InvalidInput(format!("{name} must be in 0..=1")));
        }
    }
    if !options.unclip_ratio.is_finite() || options.unclip_ratio < 0.0 {
        return Err(OcrError::InvalidInput(
            "unclip_ratio must be finite and nonnegative".into(),
        ));
    }
    Ok(())
}

fn parse_dictionary(config: &str) -> Result<(Vec<String>, bool)> {
    let documents = YamlLoader::load_from_str(config)
        .map_err(|err| OcrError::Model(format!("recognizer YAML: {err}")))?;
    let post = documents
        .first()
        .and_then(|doc| doc["PostProcess"].as_hash())
        .ok_or_else(|| OcrError::Model("recognizer YAML is missing PostProcess".into()))?;
    let entries = post
        .get(&Yaml::String("character_dict".into()))
        .and_then(Yaml::as_vec)
        .ok_or_else(|| {
            OcrError::Model("recognizer YAML is missing PostProcess.character_dict".into())
        })?;
    let dictionary = entries
        .iter()
        .enumerate()
        .map(|(index, entry)| {
            entry.as_str().map(str::to_owned).ok_or_else(|| {
                OcrError::Model(format!("character_dict entry {index} must be a string"))
            })
        })
        .collect::<Result<Vec<_>>>()?;
    // The shipped export omits the switch, but its output includes the space class.
    let use_space = match post.get(&Yaml::String("use_space_char".into())) {
        None => true,
        Some(Yaml::Boolean(value)) => *value,
        Some(_) => {
            return Err(OcrError::Model(
                "PostProcess.use_space_char must be a boolean".into(),
            ))
        }
    };
    Ok((dictionary, use_space))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dictionary_preserves_order_and_yaml_scalars() {
        let config = "PreProcess: {}\nPostProcess:\n  character_dict:\n  - 中\n  - '0'\n  - ':'\n  - \"#\"\n  - ' '\n  - あ\n";
        let (dictionary, use_space) = parse_dictionary(config).unwrap();
        assert_eq!(dictionary, ["中", "0", ":", "#", " ", "あ"]);
        assert!(use_space);
        assert!(
            !parse_dictionary(&format!("{config}  use_space_char: false\n"))
                .unwrap()
                .1
        );
        assert!(parse_dictionary("PostProcess: {}").is_err());
        assert!(parse_dictionary("PostProcess: {character_dict: [false]}").is_err());
    }

    #[test]
    fn validates_image_dimensions_and_options() {
        assert!(matches!(
            validate_input(&RgbImage::new(0, 10), &OcrOptions::default()),
            Err(OcrError::InvalidInput(_))
        ));
        let image = RgbImage::new(20, 10);
        for options in [
            OcrOptions {
                det_long_edge: 31,
                ..OcrOptions::default()
            },
            OcrOptions {
                box_threshold: f32::NAN,
                ..OcrOptions::default()
            },
            OcrOptions {
                unclip_ratio: -1.0,
                ..OcrOptions::default()
            },
        ] {
            assert!(matches!(
                validate_input(&image, &options),
                Err(OcrError::InvalidInput(_))
            ));
        }
    }

    #[test]
    fn engine_can_be_shared_between_threads() {
        fn assert_send_sync<T: Send + Sync>() {}
        assert_send_sync::<OcrEngine>();
    }
}
