//! Procedural glyphless TrueType font, `CIDToGIDMap`, and `ToUnicode` CMap.
//!
//! Generates an original, minimal, spec-compliant OpenType/TrueType binary in
//! memory where every CID maps to a zero-contour empty glyph of fixed width
//! (`GLYPH_ADVANCE_WIDTH` in `1000`-unit em space). Combined with an
//! `Identity-H` Type0 font and a `ToUnicode` CMap, each CID represents one
//! Unicode scalar, including characters that need two UTF-16 code units.

use std::collections::HashMap;
use std::fmt::Write as _;

// CID 0 is reserved for .notdef. Additional subsets share the same glyphless TTF.
const SUBSET_SIZE: usize = u16::MAX as usize;

#[derive(Default)]
pub(crate) struct TextFonts {
    indices: HashMap<char, usize>,
    chars: Vec<char>,
}

impl TextFonts {
    pub(crate) fn encode(&mut self, ch: char) -> (usize, u16) {
        let index = *self.indices.entry(ch).or_insert_with(|| {
            self.chars.push(ch);
            self.chars.len() - 1
        });
        (index / SUBSET_SIZE, (index % SUBSET_SIZE + 1) as u16)
    }

    pub(crate) fn subsets(&self) -> impl ExactSizeIterator<Item = &[char]> {
        self.chars.chunks(SUBSET_SIZE)
    }
}

/// Default CID width in PDF glyph-space units (1/1000 em), matching the
/// `hmtx` advance width in [`build_glyphless_ttf`].
pub(crate) const GLYPH_ADVANCE_WIDTH: u16 = 500;

/// Units per em of the generated glyphless TrueType font.
const UNITS_PER_EM: u16 = 1000;

/// Builds a minimal, valid TrueType (`SFNT`) font containing two empty glyphs
/// (`.notdef` at GID 0 and an empty glyph at GID 1), both with advance width
/// [`GLYPH_ADVANCE_WIDTH`] and vertical metrics `[0, 1000]`.
pub(crate) fn build_glyphless_ttf() -> Vec<u8> {
    let tables: [([u8; 4], Vec<u8>); 10] = [
        (*b"OS/2", build_os2_table()),
        (*b"cmap", build_cmap_table()),
        (*b"glyf", vec![0u8; 4]),
        (*b"head", build_head_table()),
        (*b"hhea", build_hhea_table()),
        (*b"hmtx", build_hmtx_table()),
        (*b"loca", build_loca_table()),
        (*b"maxp", build_maxp_table()),
        (*b"name", build_name_table()),
        (*b"post", build_post_table()),
    ];

    assemble_sfnt(&tables)
}

/// Builds a 65536-entry `CIDToGIDMap` (big-endian `u16` per CID) mapping every
/// used CID to the empty GID 1, with the reserved CID 0 mapped to .notdef.
pub(crate) fn build_cid_to_gid_map() -> Vec<u8> {
    let mut out = Vec::with_capacity(65536 * 2);
    out.extend_from_slice(&0u16.to_be_bytes());
    for _ in 1..65536 {
        out.extend_from_slice(&1u16.to_be_bytes());
    }
    out
}

/// Maps each used CID to its complete UTF-16BE scalar in a single bfchar entry.
pub(crate) fn build_tounicode_cmap(subset: usize, chars: &[char]) -> Vec<u8> {
    let mut s = String::new();
    s.push_str("/CIDInit /ProcSet findresource begin\n");
    s.push_str("12 dict begin\n");
    s.push_str("begincmap\n");
    s.push_str("/CIDSystemInfo <<\n");
    s.push_str("  /Registry (Adobe)\n");
    s.push_str("  /Ordering (UCS)\n");
    s.push_str("  /Supplement 0\n");
    s.push_str(">> def\n");
    writeln!(s, "/CMapName /ScanWorkshop-UCS-{subset} def").unwrap();
    s.push_str("/CMapType 2 def\n");
    s.push_str("1 begincodespacerange\n");
    s.push_str("<0000> <FFFF>\n");
    s.push_str("endcodespacerange\n");

    let mut cid = 1usize;
    for block in chars.chunks(100) {
        writeln!(s, "{} beginbfchar", block.len()).unwrap();
        for ch in block {
            write!(s, "<{cid:04X}> <").unwrap();
            for unit in ch.encode_utf16(&mut [0; 2]) {
                write!(s, "{unit:04X}").unwrap();
            }
            s.push_str(">\n");
            cid += 1;
        }
        s.push_str("endbfchar\n");
    }

    s.push_str("endcmap\n");
    s.push_str("CMapName currentdict /CMap defineresource pop\n");
    s.push_str("end\n");
    s.push_str("end\n");
    s.into_bytes()
}

fn assemble_sfnt(tables: &[([u8; 4], Vec<u8>)]) -> Vec<u8> {
    let num_tables = tables.len() as u16;
    let max_pow2 = 1u16 << (15 - num_tables.leading_zeros());
    let search_range = max_pow2 * 16;
    let entry_selector = max_pow2.trailing_zeros() as u16;
    let range_shift = num_tables * 16 - search_range;

    let header_len = 12 + tables.len() * 16;
    let mut out = Vec::with_capacity(header_len + 512);

    // SFNT offset table (TrueType sfntVersion = 0x00010000).
    out.extend_from_slice(&0x0001_0000u32.to_be_bytes());
    out.extend_from_slice(&num_tables.to_be_bytes());
    out.extend_from_slice(&search_range.to_be_bytes());
    out.extend_from_slice(&entry_selector.to_be_bytes());
    out.extend_from_slice(&range_shift.to_be_bytes());

    let mut current_offset = header_len as u32;
    let mut head_offset = 0usize;

    for (tag, data) in tables {
        if tag == b"head" {
            head_offset = current_offset as usize;
        }
        let checksum = sfnt_checksum(data);
        let length = data.len() as u32;
        out.extend_from_slice(tag);
        out.extend_from_slice(&checksum.to_be_bytes());
        out.extend_from_slice(&current_offset.to_be_bytes());
        out.extend_from_slice(&length.to_be_bytes());

        let padded_len = (data.len() + 3) & !3;
        current_offset += padded_len as u32;
    }

    for (_, data) in tables {
        out.extend_from_slice(data);
        let pad = (4 - (data.len() % 4)) % 4;
        out.resize(out.len() + pad, 0);
    }

    // Patch head.checkSumAdjustment = 0xB1B0AFBA - whole_font_checksum.
    let whole_checksum = sfnt_checksum(&out);
    let adjustment = 0xB1B0_AFBAu32.wrapping_sub(whole_checksum);
    out[head_offset + 8..head_offset + 12].copy_from_slice(&adjustment.to_be_bytes());

    out
}

fn sfnt_checksum(data: &[u8]) -> u32 {
    let mut sum = 0u32;
    let mut chunks = data.chunks_exact(4);
    for chunk in &mut chunks {
        let word = u32::from_be_bytes([chunk[0], chunk[1], chunk[2], chunk[3]]);
        sum = sum.wrapping_add(word);
    }
    let rem = chunks.remainder();
    if !rem.is_empty() {
        let mut last = [0u8; 4];
        last[..rem.len()].copy_from_slice(rem);
        sum = sum.wrapping_add(u32::from_be_bytes(last));
    }
    sum
}

fn push_u16(buf: &mut Vec<u8>, v: u16) {
    buf.extend_from_slice(&v.to_be_bytes());
}

fn push_i16(buf: &mut Vec<u8>, v: i16) {
    buf.extend_from_slice(&v.to_be_bytes());
}

fn push_u32(buf: &mut Vec<u8>, v: u32) {
    buf.extend_from_slice(&v.to_be_bytes());
}

fn build_head_table() -> Vec<u8> {
    let mut b = Vec::with_capacity(54);
    push_u32(&mut b, 0x0001_0000); // majorVersion = 1, minorVersion = 0
    push_u32(&mut b, 0x0001_0000); // fontRevision = 1.0
    push_u32(&mut b, 0); // checkSumAdjustment (patched after assembly)
    push_u32(&mut b, 0x5F0F_3CF5); // magicNumber
    push_u16(&mut b, 0x000B); // flags
    push_u16(&mut b, UNITS_PER_EM);
    b.extend_from_slice(&0i64.to_be_bytes()); // created
    b.extend_from_slice(&0i64.to_be_bytes()); // modified
    push_i16(&mut b, 0); // xMin
    push_i16(&mut b, 0); // yMin
    push_i16(&mut b, GLYPH_ADVANCE_WIDTH as i16); // xMax
    push_i16(&mut b, UNITS_PER_EM as i16); // yMax
    push_u16(&mut b, 0); // macStyle
    push_u16(&mut b, 8); // lowestRecPPEM
    push_i16(&mut b, 2); // fontDirectionHint
    push_i16(&mut b, 0); // indexToLocFormat (short 16-bit offsets)
    push_i16(&mut b, 0); // glyphDataFormat
    debug_assert_eq!(b.len(), 54);
    b
}

fn build_hhea_table() -> Vec<u8> {
    let mut b = Vec::with_capacity(36);
    push_u32(&mut b, 0x0001_0000); // version 1.0
    push_i16(&mut b, UNITS_PER_EM as i16); // ascender
    push_i16(&mut b, 0); // descender
    push_i16(&mut b, 0); // lineGap
    push_u16(&mut b, GLYPH_ADVANCE_WIDTH); // advanceWidthMax
    push_i16(&mut b, 0); // minLeftSideBearing
    push_i16(&mut b, 0); // minRightSideBearing
    push_i16(&mut b, 0); // xMaxExtent
    push_i16(&mut b, 1); // caretSlopeRise
    push_i16(&mut b, 0); // caretSlopeRun
    push_i16(&mut b, 0); // caretOffset
    for _ in 0..4 {
        push_i16(&mut b, 0); // reserved
    }
    push_i16(&mut b, 0); // metricDataFormat
    push_u16(&mut b, 2); // numberOfHMetrics
    debug_assert_eq!(b.len(), 36);
    b
}

fn build_hmtx_table() -> Vec<u8> {
    let mut b = Vec::with_capacity(8);
    // GID 0 (.notdef)
    push_u16(&mut b, GLYPH_ADVANCE_WIDTH);
    push_i16(&mut b, 0);
    // GID 1 (empty glyph)
    push_u16(&mut b, GLYPH_ADVANCE_WIDTH);
    push_i16(&mut b, 0);
    b
}

fn build_loca_table() -> Vec<u8> {
    // 2 glyphs -> 3 short offsets, all 0 (every glyph has length 0).
    let mut b = Vec::with_capacity(6);
    push_u16(&mut b, 0);
    push_u16(&mut b, 0);
    push_u16(&mut b, 0);
    b
}

fn build_maxp_table() -> Vec<u8> {
    let mut b = Vec::with_capacity(32);
    push_u32(&mut b, 0x0001_0000); // version 1.0
    push_u16(&mut b, 2); // numGlyphs
    push_u16(&mut b, 0); // maxPoints
    push_u16(&mut b, 0); // maxContours
    push_u16(&mut b, 0); // maxCompositePoints
    push_u16(&mut b, 0); // maxCompositeContours
    push_u16(&mut b, 2); // maxZones
    for _ in 0..8 {
        push_u16(&mut b, 0);
    }
    debug_assert_eq!(b.len(), 32);
    b
}

fn build_os2_table() -> Vec<u8> {
    let mut b = Vec::with_capacity(96);
    push_u16(&mut b, 4); // version
    push_i16(&mut b, GLYPH_ADVANCE_WIDTH as i16); // xAvgCharWidth
    push_u16(&mut b, 400); // usWeightClass (Regular)
    push_u16(&mut b, 5); // usWidthClass (Medium)
    push_u16(&mut b, 0); // fsType (installable embedding)
    push_i16(&mut b, 650); // ySubscriptXSize
    push_i16(&mut b, 600); // ySubscriptYSize
    push_i16(&mut b, 0); // ySubscriptXOffset
    push_i16(&mut b, 75); // ySubscriptYOffset
    push_i16(&mut b, 650); // ySuperscriptXSize
    push_i16(&mut b, 600); // ySuperscriptYSize
    push_i16(&mut b, 0); // ySuperscriptXOffset
    push_i16(&mut b, 350); // ySuperscriptYOffset
    push_i16(&mut b, 50); // yStrikeoutSize
    push_i16(&mut b, 300); // yStrikeoutPosition
    push_i16(&mut b, 0); // sFamilyClass
    b.extend_from_slice(&[0u8; 10]); // panose
    push_u32(&mut b, 1); // ulUnicodeRange1 (Basic Latin)
    push_u32(&mut b, 0); // ulUnicodeRange2
    push_u32(&mut b, 0); // ulUnicodeRange3
    push_u32(&mut b, 0); // ulUnicodeRange4
    b.extend_from_slice(b"SCWS"); // achVendID
    push_u16(&mut b, 0x0040); // fsSelection (REGULAR)
    push_u16(&mut b, 0x0020); // usFirstCharIndex
    push_u16(&mut b, 0xFFFF); // usLastCharIndex
    push_i16(&mut b, UNITS_PER_EM as i16); // sTypoAscender
    push_i16(&mut b, 0); // sTypoDescender
    push_i16(&mut b, 0); // sTypoLineGap
    push_u16(&mut b, UNITS_PER_EM); // usWinAscent
    push_u16(&mut b, 0); // usWinDescent
    push_u32(&mut b, 1); // ulCodePageRange1 (Latin 1)
    push_u32(&mut b, 0); // ulCodePageRange2
    push_i16(&mut b, 500); // sxHeight
    push_i16(&mut b, 700); // sCapHeight
    push_u16(&mut b, 0); // usDefaultChar
    push_u16(&mut b, 0x0020); // usBreakChar
    push_u16(&mut b, 0); // usMaxContext
    debug_assert_eq!(b.len(), 96);
    b
}

fn build_cmap_table() -> Vec<u8> {
    let mut b = Vec::with_capacity(52);
    // cmap header: version 0, 2 encoding records sharing one format-4 subtable.
    push_u16(&mut b, 0);
    push_u16(&mut b, 2);
    // Record 0: Unicode BMP (platform 0, encoding 3) -> offset 20.
    push_u16(&mut b, 0);
    push_u16(&mut b, 3);
    push_u32(&mut b, 20);
    // Record 1: Windows Unicode BMP (platform 3, encoding 1) -> offset 20.
    push_u16(&mut b, 3);
    push_u16(&mut b, 1);
    push_u32(&mut b, 20);

    // Format 4 subtable: 2 segments (U+0020 -> GID 1, sentinel U+FFFF -> GID 0).
    push_u16(&mut b, 4); // format
    push_u16(&mut b, 32); // length
    push_u16(&mut b, 0); // language
    push_u16(&mut b, 4); // segCountX2 (2 segments)
    push_u16(&mut b, 4); // searchRange
    push_u16(&mut b, 1); // entrySelector
    push_u16(&mut b, 0); // rangeShift
                         // endCode
    push_u16(&mut b, 0x0020);
    push_u16(&mut b, 0xFFFF);
    // reservedPad
    push_u16(&mut b, 0);
    // startCode
    push_u16(&mut b, 0x0020);
    push_u16(&mut b, 0xFFFF);
    // idDelta: (0x0020 + delta) mod 65536 == 1 => delta = 1 - 0x0020
    push_u16(&mut b, 1u16.wrapping_sub(0x0020));
    push_u16(&mut b, 1);
    // idRangeOffset
    push_u16(&mut b, 0);
    push_u16(&mut b, 0);
    debug_assert_eq!(b.len(), 52);
    b
}

fn build_name_table() -> Vec<u8> {
    let entries: [(u16, &str); 4] = [
        (1, "GlyphLessFont"), // Font Family
        (2, "Regular"),       // Font Subfamily
        (4, "GlyphLessFont"), // Full Font Name
        (6, "GlyphLessFont"), // PostScript Name
    ];

    let mut string_storage = Vec::new();
    let mut records = Vec::with_capacity(entries.len());

    for (name_id, text) in entries {
        let offset = string_storage.len() as u16;
        for unit in text.encode_utf16() {
            string_storage.extend_from_slice(&unit.to_be_bytes());
        }
        let len = string_storage.len() as u16 - offset;
        records.push((name_id, len, offset));
    }

    let storage_offset = (6 + records.len() * 12) as u16;
    let mut b = Vec::with_capacity(storage_offset as usize + string_storage.len());
    push_u16(&mut b, 0); // format 0
    push_u16(&mut b, records.len() as u16); // count
    push_u16(&mut b, storage_offset);

    for (name_id, len, offset) in records {
        push_u16(&mut b, 3); // platformID: Windows
        push_u16(&mut b, 1); // encodingID: Unicode BMP
        push_u16(&mut b, 0x0409); // languageID: en-US
        push_u16(&mut b, name_id);
        push_u16(&mut b, len);
        push_u16(&mut b, offset);
    }

    b.extend_from_slice(&string_storage);
    b
}

fn build_post_table() -> Vec<u8> {
    let mut b = Vec::with_capacity(32);
    push_u32(&mut b, 0x0003_0000); // format 3.0 (no glyph names)
    push_u32(&mut b, 0); // italicAngle
    push_i16(&mut b, 0); // underlinePosition
    push_i16(&mut b, 0); // underlineThickness
    push_u32(&mut b, 1); // isFixedPitch
    push_u32(&mut b, 0); // minMemType42
    push_u32(&mut b, 0); // maxMemType42
    push_u32(&mut b, 0); // minMemType1
    push_u32(&mut b, 0); // maxMemType1
    debug_assert_eq!(b.len(), 32);
    b
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn full_subset_rolls_over_and_preserves_existing_cids() {
        let mut fonts = TextFonts::default();
        let mut chars = (0..=0x10ffff).filter_map(char::from_u32);
        let first = chars.next().unwrap();
        assert_eq!(fonts.encode(first), (0, 1));
        for cid in 2..=u16::MAX {
            assert_eq!(fonts.encode(chars.next().unwrap()), (0, cid));
        }
        assert_eq!(fonts.encode(chars.next().unwrap()), (1, 1));
        assert_eq!(fonts.encode(first), (0, 1));
        assert_eq!(fonts.subsets().len(), 2);
    }

    #[test]
    fn glyphless_ttf_has_valid_sfnt_header_and_checksum() {
        let ttf = build_glyphless_ttf();
        assert_eq!(&ttf[0..4], &0x0001_0000u32.to_be_bytes());
        assert_eq!(u16::from_be_bytes([ttf[4], ttf[5]]), 10);
        // Whole-font SFNT checksum must equal 0xB1B0AFBA after head.checkSumAdjustment.
        assert_eq!(sfnt_checksum(&ttf), 0xB1B0_AFBA);
    }
}
