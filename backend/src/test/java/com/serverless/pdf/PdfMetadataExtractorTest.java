package com.serverless.pdf;

import org.apache.pdfbox.pdmodel.PDDocument;
import org.apache.pdfbox.pdmodel.PDDocumentInformation;
import org.apache.pdfbox.pdmodel.PDPage;
import org.junit.jupiter.api.Test;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

class PdfMetadataExtractorTest {

    private final PdfMetadataExtractor extractor = new PdfMetadataExtractor();

    @Test
    void extractsSinglePageAndMetadata() throws IOException {
        byte[] pdfBytes = createSamplePdf(1, "Quarterly Report", "Engineering Team");

        PdfMetadata metadata = extractor.extract(pdfBytes);

        assertEquals(1, metadata.pageCount());
        assertEquals("Quarterly Report", metadata.title());
        assertEquals("Engineering Team", metadata.author());
    }

    @Test
    void extractsMultiPageWithoutOptionalMetadata() throws IOException {
        byte[] pdfBytes = createSamplePdf(3, "   ", null);

        PdfMetadata metadata = extractor.extract(pdfBytes);

        assertEquals(3, metadata.pageCount());
        assertNull(metadata.title());
        assertNull(metadata.author());
    }

    @Test
    void throwsOnEmptyOrNullBytes() {
        PdfExtractionException emptyEx = assertThrows(PdfExtractionException.class, () -> extractor.extract(new byte[0]));
        assertTrue(emptyEx.getMessage().contains("empty"));

        PdfExtractionException nullEx = assertThrows(PdfExtractionException.class, () -> extractor.extract(null));
        assertTrue(nullEx.getMessage().contains("empty"));
    }

    @Test
    void throwsOnCorruptedBytes() {
        byte[] corrupted = "not-a-valid-pdf-stream".getBytes(StandardCharsets.UTF_8);

        PdfExtractionException ex = assertThrows(PdfExtractionException.class, () -> extractor.extract(corrupted));
        assertTrue(ex.getMessage().contains("Failed to parse PDF document"));
    }

    static byte[] createSamplePdf(int pages, String title, String author) throws IOException {
        try (PDDocument document = new PDDocument();
             ByteArrayOutputStream outputStream = new ByteArrayOutputStream()) {
            for (int i = 0; i < pages; i++) {
                document.addPage(new PDPage());
            }
            PDDocumentInformation info = new PDDocumentInformation();
            if (title != null) {
                info.setTitle(title);
            }
            if (author != null) {
                info.setAuthor(author);
            }
            document.setDocumentInformation(info);
            document.save(outputStream);
            return outputStream.toByteArray();
        }
    }
}
