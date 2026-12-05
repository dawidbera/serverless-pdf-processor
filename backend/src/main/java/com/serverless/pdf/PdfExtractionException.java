package com.serverless.pdf;

/**
 * Unchecked exception thrown when a PDF stream is empty, malformed, or unreadable.
 * Propagating this exception allows AWS Lambda retry and DLQ routing to handle the failure.
 */
public class PdfExtractionException extends RuntimeException {

    /**
     * Creates an exception with a descriptive failure message.
     *
     * @param message explanation of the PDF parsing failure
     */
    public PdfExtractionException(String message) {
        super(message);
    }

    /**
     * Creates an exception wrapping the underlying parsing error.
     *
     * @param message explanation of the PDF parsing failure
     * @param cause   root exception raised by the PDF parser
     */
    public PdfExtractionException(String message, Throwable cause) {
        super(message, cause);
    }
}
