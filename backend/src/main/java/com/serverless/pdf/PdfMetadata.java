package com.serverless.pdf;

/**
 * Extracted document properties returned by {@link PdfMetadataExtractor}.
 *
 * @param pageCount total page count in the PDF document
 * @param title     optional document title (null when blank or unset)
 * @param author    optional document author (null when blank or unset)
 */
public record PdfMetadata(int pageCount, String title, String author) {
}
