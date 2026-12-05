package com.serverless.pdf;

/**
 * JSON report payload emitted to SQS after processing an uploaded PDF object.
 *
 * @param bucket      source S3 bucket name
 * @param key         decoded S3 object key
 * @param sizeBytes   raw PDF payload size in bytes
 * @param pageCount   number of pages extracted from the PDF
 * @param title       optional PDF document title metadata (null when absent)
 * @param author      optional PDF document author metadata (null when absent)
 * @param processedAt ISO-8601 UTC timestamp of processing completion
 * @param status      processing outcome marker (e.g. {@code PROCESSED})
 */
public record PdfReport(
        String bucket,
        String key,
        long sizeBytes,
        int pageCount,
        String title,
        String author,
        String processedAt,
        String status
) {
}
