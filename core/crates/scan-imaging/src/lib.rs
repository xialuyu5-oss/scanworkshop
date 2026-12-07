//! Offline decoding, page detection, rectification and enhancement of scanned documents.

mod codec;
mod detect;
mod enhance;
mod geometry;

pub use codec::{
    decode_image, encode_jpeg, encode_png, load_image, save_jpeg, save_png,
    SUPPORTED_IMAGE_EXTENSIONS,
};
pub use detect::{detect_document, detect_document_luma, DetectOptions, Detection};
pub use enhance::{enhance, EnhanceOptions, Filter};
pub use geometry::{
    estimate_output_size, resize_to_fit, rotate, warp_perspective, warp_perspective_with_aspect,
    Rotation, WarpOptions,
};
pub use image::RgbImage;
pub use scan_types::{Point, Quad};

/// Failure to decode, encode, rectify or access an image.
#[derive(Debug, thiserror::Error)]
pub enum ImagingError {
    /// The input is unsupported, malformed or exceeds the decoder limits.
    #[error("cannot decode image: {0}")]
    Decode(String),
    /// The encoder could not represent the image.
    #[error("cannot encode image: {0}")]
    Encode(String),
    /// Dimensions, geometry or parameters are invalid.
    #[error("invalid input: {0}")]
    InvalidInput(String),
    /// The caller's path could not be read or written.
    #[error(transparent)]
    Io(#[from] std::io::Error),
}

/// Result of a fallible imaging operation.
pub type Result<T> = std::result::Result<T, ImagingError>;

/// Geometry and appearance changes to apply to one scanned page.
#[derive(Debug, Clone, Default)]
pub struct PageRecipe {
    /// Source outline, or the entire image when absent.
    pub quad: Option<Quad>,
    /// Clockwise rotation after rectification.
    pub rotation: Rotation,
    /// Final filter and tonal adjustments.
    pub enhance: EnhanceOptions,
    /// Optional long-edge limit for the output.
    pub max_long_edge: Option<u32>,
}

/// Rectifies (or scales) the page, rotates it and applies the chosen filter.
pub fn process_page(image: &RgbImage, recipe: &PageRecipe) -> Result<RgbImage> {
    process_page_with_aspect(image, recipe, None)
}

/// Rectifies with an optional known width/height before applying the recipe rotation.
pub fn process_page_with_aspect(
    image: &RgbImage,
    recipe: &PageRecipe,
    aspect: Option<f64>,
) -> Result<RgbImage> {
    use std::borrow::Cow;
    if image.width() == 0 || image.height() == 0 || recipe.max_long_edge == Some(0) {
        return Err(ImagingError::InvalidInput(
            "page dimensions must be positive".into(),
        ));
    }
    let quad = recipe
        .quad
        .or_else(|| aspect.map(|_| Quad::full(image.width(), image.height())));
    let page = match (quad, recipe.max_long_edge) {
        (Some(quad), cap) => Cow::Owned(warp_perspective_with_aspect(
            image,
            &quad,
            &WarpOptions {
                max_long_edge: cap,
                output_size: None,
            },
            aspect,
        )?),
        (None, Some(cap)) if cap < image.width().max(image.height()) => {
            Cow::Owned(resize_to_fit(image, cap))
        }
        _ => Cow::Borrowed(image),
    };
    let page = if recipe.rotation == Rotation::Deg0 {
        page
    } else {
        Cow::Owned(rotate(&page, recipe.rotation))
    };
    Ok(enhance(&page, &recipe.enhance))
}
