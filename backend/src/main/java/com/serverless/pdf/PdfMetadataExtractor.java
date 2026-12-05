package com.serverless.pdf;

import org.apache.pdfbox.Loader;
import org.apache.pdfbox.pdmodel.PDDocument;
import org.apache.pdfbox.pdmodel.PDDocumentInformation;

import java.io.IOException;

/**
 * Parses PDF byte streams using Apache PDFBox and extracts page count and document metadata.
 */
public class PdfMetadataExtractor {

    /**
     * Parses raw PDF bytes and returns page count, title, and author metadata.
     *
     * @param pdfBytes raw bytes of the uploaded PDF object
     * @return extracted {@link PdfMetadata}
     * @throws PdfExtractionException when {@code pdfBytes} is null, empty, or not a valid PDF
     */
    public PdfMetadata extract(byte[] pdfBytes) {
        if (pdfBytes == null || pdfBytes.length == 0) {
            throw new PdfExtractionException("PDF payload is empty");
        }

        try (PDDocument document = Loader.loadPDF(pdfBytes)) {
            int pageCount = document.getNumberOfPages();
            if (pageCount <= 0) {
                throw new PdfExtractionException("PDF document contains no pages");
            }

            PDDocumentInformation info = document.getDocumentInformation();
            String title = info != null ? normalizeMetadata(info.getTitle()) : null;
            String author = info != null ? normalizeMetadata(info.getAuthor()) : null;

            return new PdfMetadata(pageCount, title, author);
        } catch (PdfExtractionException ex) {
            throw ex;
        } catch (IOException | RuntimeException ex) {
            throw new PdfExtractionException("Failed to parse PDF document: " + ex.getMessage(), ex);
        }
    }

    private static String normalizeMetadata(String value) {
        if (value == null) {
            return null;
        }
        String trimmed = value.trim();
        return trimmed.isEmpty() ? null : trimmed;
    }
}
