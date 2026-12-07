use crate::{ImagingError, Result, RgbImage};
use image::{
    codecs::{jpeg::JpegEncoder, png::PngEncoder},
    metadata::Orientation,
    DynamicImage, ImageDecoder, ImageReader,
};
use std::{
    fs,
    io::{BufReader, Cursor, Write},
    path::Path,
};

/// Lowercase file extensions supported by [`decode_image`].
///
/// HEIC/HEIF is intentionally excluded: pure-Rust permissive decoding is not
/// available and platform transcoding is not yet wired.
pub const SUPPORTED_IMAGE_EXTENSIONS: &[&str] =
    &["jpg", "jpeg", "png", "webp", "bmp", "tif", "tiff", "gif"];

/// Decodes JPEG, PNG, WebP, BMP, TIFF or GIF as RGB8 in EXIF display orientation.
///
/// Animated GIFs decode their first frame. Images with an alpha channel are
/// composited onto a white paper background so transparent areas do not turn black.
pub fn decode_image(bytes: &[u8]) -> Result<RgbImage> {
    let format = image::guess_format(bytes).map_err(decode_error)?;
    let mut decoder = ImageReader::with_format(Cursor::new(bytes), format)
        .into_decoder()
        .map_err(decode_error)?;
    let (w, h) = decoder.dimensions();
    if w == 0
        || h == 0
        || decoder.total_bytes() > 512 << 20
        || u64::from(w) * u64::from(h) > (512 << 20) / 3
    {
        return Err(ImagingError::Decode(
            "invalid or excessive image dimensions".into(),
        ));
    }
    let orientation = decoder.orientation().map_err(decode_error)?;
    oriented_pixels(decoder, orientation)
}

pub(crate) fn decode_error(err: image::ImageError) -> ImagingError {
    ImagingError::Decode(err.to_string())
}

pub(crate) fn open_decoder(path: &Path, max_file_bytes: u64) -> Result<(impl ImageDecoder, u64)> {
    let file = fs::File::open(path)?;
    let bytes = file.metadata()?.len();
    if bytes > max_file_bytes {
        return Err(ImagingError::Decode("excessive image file size".into()));
    }
    let decoder = ImageReader::new(BufReader::new(file))
        .with_guessed_format()?
        .into_decoder()
        .map_err(decode_error)?;
    Ok((decoder, bytes))
}

pub(crate) fn oriented_pixels(
    decoder: impl ImageDecoder,
    orientation: Orientation,
) -> Result<RgbImage> {
    let mut image = DynamicImage::from_decoder(decoder).map_err(decode_error)?;
    image.apply_orientation(orientation);
    Ok(flatten_to_rgb8(image))
}

fn flatten_to_rgb8(image: DynamicImage) -> RgbImage {
    if !image.color().has_alpha() {
        return image.into_rgb8();
    }
    let rgba = image.into_rgba8();
    let (w, h) = rgba.dimensions();
    let mut raw = Vec::with_capacity((w as usize) * (h as usize) * 3);
    for px in rgba.pixels() {
        let a = u16::from(px[3]);
        let inv = 255 - a;
        for c in 0..3 {
            let blended = (u16::from(px[c]) * a + 255 * inv + 127) / 255;
            raw.push(blended as u8);
        }
    }
    RgbImage::from_raw(w, h, raw).expect("buffer matches dimensions")
}

/// Reads and decodes the image at the supplied path.
pub fn load_image(path: &Path) -> Result<RgbImage> {
    decode_image(&fs::read(path)?)
}

fn check_image(image: &RgbImage) -> Result<()> {
    if image.width() == 0 || image.height() == 0 {
        return Err(ImagingError::InvalidInput(
            "cannot encode an empty image".into(),
        ));
    }
    Ok(())
}

/// Encodes an RGB image as JPEG at quality 1 through 100.
pub fn encode_jpeg(image: &RgbImage, quality: u8) -> Result<Vec<u8>> {
    check_image(image)?;
    if !(1..=100).contains(&quality) || image.width().max(image.height()) > u32::from(u16::MAX) {
        return Err(ImagingError::InvalidInput(
            "JPEG needs quality 1..=100 and dimensions <= 65535".into(),
        ));
    }
    let mut bytes = Vec::new();
    JpegEncoder::new_with_quality(&mut bytes, quality)
        .encode_image(image)
        .map_err(|e| ImagingError::Encode(e.to_string()))?;
    Ok(bytes)
}

/// Encodes a lossless RGB8 PNG.
pub fn encode_png(image: &RgbImage) -> Result<Vec<u8>> {
    check_image(image)?;
    let mut bytes = Vec::new();
    image
        .write_with_encoder(PngEncoder::new(&mut bytes))
        .map_err(|e| ImagingError::Encode(e.to_string()))?;
    Ok(bytes)
}

/// Encodes the image as JPEG and writes it to the supplied path.
pub fn save_jpeg(image: &RgbImage, path: &Path, quality: u8) -> Result<()> {
    let bytes = encode_jpeg(image, quality)?;
    fs::File::create(path)?.write_all(&bytes)?;
    Ok(())
}

/// Encodes the image as a lossless PNG and writes it to the supplied path.
pub fn save_png(image: &RgbImage, path: &Path) -> Result<()> {
    let bytes = encode_png(image)?;
    fs::File::create(path)?.write_all(&bytes)?;
    Ok(())
}
