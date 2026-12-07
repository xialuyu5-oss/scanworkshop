//! Minimal JPEG marker parser for pass-through PDF embedding (`DCTDecode`).

use crate::{PdfError, Result};

/// Color space of a validated JPEG image supported by PDF `DCTDecode`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum JpegColorSpace {
    DeviceGray,
    DeviceRgb,
}

impl JpegColorSpace {
    pub(crate) fn pdf_name(self) -> &'static str {
        match self {
            Self::DeviceGray => "/DeviceGray",
            Self::DeviceRgb => "/DeviceRGB",
        }
    }
}

/// Metadata parsed from a JPEG's Start-Of-Frame marker.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct JpegInfo {
    pub(crate) width: u32,
    pub(crate) height: u32,
    pub(crate) color_space: JpegColorSpace,
}

/// Validates a complete JPEG byte stream and extracts its dimensions and color space.
///
/// Supports 8-bit greyscale (1 component) and YCbCr/RGB (3 components) baseline,
/// extended sequential, and progressive JPEGs (`SOF0`, `SOF1`, `SOF2`). Rejects
/// CMYK/4-component JPEGs, non-8-bit precision, unsupported SOF modes, and
/// truncated or structurally broken streams with [`PdfError::UnsupportedImage`].
pub(crate) fn parse_jpeg(data: &[u8]) -> Result<JpegInfo> {
    if data.len() < 4 || data[0] != 0xFF || data[1] != 0xD8 {
        return Err(PdfError::UnsupportedImage(
            "missing JPEG SOI marker".to_string(),
        ));
    }

    let mut pos = 2usize;
    let mut info: Option<JpegInfo> = None;
    let mut saw_eoi = false;

    while pos < data.len() {
        // Expect marker prefix 0xFF.
        if data[pos] != 0xFF {
            return Err(PdfError::UnsupportedImage(format!(
                "corrupt JPEG stream: expected 0xFF marker prefix at byte {pos}"
            )));
        }
        // Skip any fill 0xFF bytes.
        while pos < data.len() && data[pos] == 0xFF {
            pos += 1;
        }
        if pos >= data.len() {
            return Err(PdfError::UnsupportedImage(
                "truncated JPEG stream at marker".to_string(),
            ));
        }

        let marker = data[pos];
        pos += 1;

        match marker {
            // Stuffed zero is not a valid marker outside entropy-coded scan data.
            0x00 => {
                return Err(PdfError::UnsupportedImage(
                    "unexpected 0xFF00 outside JPEG scan data".to_string(),
                ));
            }
            // EOI: End of Image.
            0xD9 => {
                saw_eoi = true;
                break;
            }
            // Standalone markers without payload length (TEM, RST0..RST7, SOI).
            0x01 | 0xD0..=0xD8 => continue,
            // SOS: Start of Scan — header segment followed by entropy-coded data.
            0xDA => {
                if pos + 2 > data.len() {
                    return Err(PdfError::UnsupportedImage(
                        "truncated JPEG SOS length".to_string(),
                    ));
                }
                let seg_len = u16::from_be_bytes([data[pos], data[pos + 1]]) as usize;
                if seg_len < 2 || pos + seg_len > data.len() {
                    return Err(PdfError::UnsupportedImage(
                        "truncated JPEG SOS segment".to_string(),
                    ));
                }
                pos += seg_len;

                // Scan through entropy-coded data until the next non-stuffed,
                // non-restart marker (typically EOI or another scan/table in progressive JPEG).
                let mut found_next_marker = false;
                while pos < data.len() {
                    if data[pos] == 0xFF {
                        let ff_start = pos;
                        while pos < data.len() && data[pos] == 0xFF {
                            pos += 1;
                        }
                        if pos >= data.len() {
                            return Err(PdfError::UnsupportedImage(
                                "truncated JPEG stream inside scan data".to_string(),
                            ));
                        }
                        let next = data[pos];
                        if next == 0x00 || (0xD0..=0xD7).contains(&next) {
                            // Byte stuffing (0xFF00) or restart marker (RSTm): stay in scan.
                            pos += 1;
                            continue;
                        }
                        // Rewind to the last 0xFF before the marker byte so the outer loop parses it.
                        pos = ff_start;
                        found_next_marker = true;
                        break;
                    }
                    pos += 1;
                }
                if !found_next_marker {
                    return Err(PdfError::UnsupportedImage(
                        "truncated JPEG stream: missing EOI after scan data".to_string(),
                    ));
                }
            }
            // Supported SOF markers: baseline (C0), extended sequential (C1), progressive (C2).
            0xC0..=0xC2 => {
                if pos + 2 > data.len() {
                    return Err(PdfError::UnsupportedImage(
                        "truncated JPEG SOF length".to_string(),
                    ));
                }
                let seg_len = u16::from_be_bytes([data[pos], data[pos + 1]]) as usize;
                if seg_len < 8 || pos + seg_len > data.len() {
                    return Err(PdfError::UnsupportedImage(
                        "truncated JPEG SOF segment".to_string(),
                    ));
                }
                let precision = data[pos + 2];
                let height = u16::from_be_bytes([data[pos + 3], data[pos + 4]]) as u32;
                let width = u16::from_be_bytes([data[pos + 5], data[pos + 6]]) as u32;
                let components = data[pos + 7];

                if seg_len < 8 + 3 * (components as usize) {
                    return Err(PdfError::UnsupportedImage(
                        "invalid JPEG SOF component table length".to_string(),
                    ));
                }
                if precision != 8 {
                    return Err(PdfError::UnsupportedImage(format!(
                        "unsupported JPEG bit depth {precision} (only 8-bit is supported)"
                    )));
                }
                if width == 0 || height == 0 {
                    return Err(PdfError::UnsupportedImage(
                        "JPEG has zero width or height".to_string(),
                    ));
                }

                let color_space = match components {
                    1 => JpegColorSpace::DeviceGray,
                    3 => JpegColorSpace::DeviceRgb,
                    4 => {
                        return Err(PdfError::UnsupportedImage(
                            "CMYK / 4-component JPEG is not supported".to_string(),
                        ));
                    }
                    n => {
                        return Err(PdfError::UnsupportedImage(format!(
                            "unsupported JPEG component count: {n}"
                        )));
                    }
                };

                info = Some(JpegInfo {
                    width,
                    height,
                    color_space,
                });
                pos += seg_len;
            }
            // Unsupported SOF markers (lossless, differential, arithmetic coding).
            0xC3 | 0xC5..=0xC7 | 0xC9..=0xCB | 0xCD..=0xCF => {
                return Err(PdfError::UnsupportedImage(format!(
                    "unsupported JPEG frame type 0xFF{marker:02X}"
                )));
            }
            // All other variable-length marker segments (APPn, DQT, DHT, DRI, COM, etc.).
            _ => {
                if pos + 2 > data.len() {
                    return Err(PdfError::UnsupportedImage(
                        "truncated JPEG marker segment length".to_string(),
                    ));
                }
                let seg_len = u16::from_be_bytes([data[pos], data[pos + 1]]) as usize;
                if seg_len < 2 || pos + seg_len > data.len() {
                    return Err(PdfError::UnsupportedImage(
                        "truncated JPEG marker segment".to_string(),
                    ));
                }
                pos += seg_len;
            }
        }
    }

    if !saw_eoi {
        return Err(PdfError::UnsupportedImage(
            "truncated JPEG stream: missing EOI marker".to_string(),
        ));
    }

    info.ok_or_else(|| PdfError::UnsupportedImage("JPEG stream contains no SOF marker".to_string()))
}
