//! PDF page counting for ScanWorkshop, backed by `lopdf`.

use lopdf::Document;

use crate::{PdfError, Result};

/// Returns the number of pages in `pdf`.
pub(crate) fn page_count(pdf: &[u8]) -> Result<usize> {
    let doc = load_unencrypted(pdf)?;
    Ok(doc.get_pages().len())
}

fn load_unencrypted(pdf: &[u8]) -> Result<Document> {
    let doc = Document::load_mem(pdf).map_err(|err| match err {
        lopdf::Error::Decryption(inner) => {
            PdfError::Parse(format!("encrypted PDF is not supported: {inner}"))
        }
        other => PdfError::Parse(other.to_string()),
    })?;

    if doc.is_encrypted() || doc.trailer.has(b"Encrypt") {
        return Err(PdfError::Parse(
            "encrypted PDFs are not supported".to_string(),
        ));
    }

    // Ensure the document has a readable Catalog dictionary.
    doc.catalog()
        .map_err(|e| PdfError::Parse(format!("missing or invalid PDF catalog: {e}")))?;

    Ok(doc)
}
