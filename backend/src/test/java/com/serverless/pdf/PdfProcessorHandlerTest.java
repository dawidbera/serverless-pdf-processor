package com.serverless.pdf;

import com.amazonaws.services.lambda.runtime.Context;
import com.amazonaws.services.lambda.runtime.LambdaLogger;
import com.amazonaws.services.lambda.runtime.events.S3Event;
import com.amazonaws.services.lambda.runtime.events.models.s3.S3EventNotification.S3BucketEntity;
import com.amazonaws.services.lambda.runtime.events.models.s3.S3EventNotification.S3Entity;
import com.amazonaws.services.lambda.runtime.events.models.s3.S3EventNotification.S3EventNotificationRecord;
import com.amazonaws.services.lambda.runtime.events.models.s3.S3EventNotification.S3ObjectEntity;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import software.amazon.awssdk.core.ResponseBytes;
import software.amazon.awssdk.services.s3.S3Client;
import software.amazon.awssdk.services.s3.model.GetObjectRequest;
import software.amazon.awssdk.services.s3.model.GetObjectResponse;
import software.amazon.awssdk.services.s3.model.S3Exception;
import software.amazon.awssdk.services.sqs.SqsClient;
import software.amazon.awssdk.services.sqs.model.SendMessageRequest;
import software.amazon.awssdk.services.sqs.model.SendMessageResponse;
import software.amazon.awssdk.services.sqs.model.SqsException;

import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class PdfProcessorHandlerTest {

    private static final ObjectMapper OBJECT_MAPPER = new ObjectMapper();
    private static final String QUEUE_URL = "http://localhost:4566/000000000000/pdf-results-queue";

    @Mock
    private S3Client s3Client;

    @Mock
    private SqsClient sqsClient;

    @Mock
    private Context context;

    @Mock
    private LambdaLogger lambdaLogger;

    private PdfProcessorHandler handler;

    @BeforeEach
    void setUp() {
        Map<String, String> env = Map.of(PdfProcessorHandler.ENV_RESULTS_QUEUE_URL, QUEUE_URL);
        handler = new PdfProcessorHandler(s3Client, sqsClient, new PdfMetadataExtractor(), env::get);
    }

    @Test
    void processesValidPdfAndPublishesJsonReportToSqs() throws Exception {
        byte[] pdfBytes = PdfMetadataExtractorTest.createSamplePdf(2, "Invoice 2026", "Acme Billing");
        S3Event event = createS3Event("pdf-uploads", "uploads/my+invoice%202026.pdf");

        when(context.getLogger()).thenReturn(lambdaLogger);
        when(s3Client.getObjectAsBytes(any(GetObjectRequest.class)))
                .thenReturn(ResponseBytes.fromByteArray(GetObjectResponse.builder().build(), pdfBytes));
        when(sqsClient.sendMessage(any(SendMessageRequest.class)))
                .thenReturn(SendMessageResponse.builder().messageId("msg-123").build());

        String result = handler.handleRequest(event, context);

        assertEquals("Processed 1 PDF file(s)", result);

        ArgumentCaptor<GetObjectRequest> getCaptor = ArgumentCaptor.forClass(GetObjectRequest.class);
        verify(s3Client).getObjectAsBytes(getCaptor.capture());
        assertEquals("pdf-uploads", getCaptor.getValue().bucket());
        assertEquals("uploads/my invoice 2026.pdf", getCaptor.getValue().key());

        ArgumentCaptor<SendMessageRequest> sqsCaptor = ArgumentCaptor.forClass(SendMessageRequest.class);
        verify(sqsClient).sendMessage(sqsCaptor.capture());
        assertEquals(QUEUE_URL, sqsCaptor.getValue().queueUrl());

        PdfReport report = OBJECT_MAPPER.readValue(sqsCaptor.getValue().messageBody(), PdfReport.class);
        assertEquals("pdf-uploads", report.bucket());
        assertEquals("uploads/my invoice 2026.pdf", report.key());
        assertEquals(pdfBytes.length, report.sizeBytes());
        assertEquals(2, report.pageCount());
        assertEquals("Invoice 2026", report.title());
        assertEquals("Acme Billing", report.author());
        assertEquals("PROCESSED", report.status());
        assertNotNull(report.processedAt());
        assertFalse(report.processedAt().isBlank());
    }

    @Test
    void throwsOnCorruptedPdfAndDoesNotPublishToSqs() {
        byte[] corrupted = "not-a-pdf".getBytes(StandardCharsets.UTF_8);
        S3Event event = createS3Event("pdf-uploads", "uploads/corrupted.pdf");

        when(s3Client.getObjectAsBytes(any(GetObjectRequest.class)))
                .thenReturn(ResponseBytes.fromByteArray(GetObjectResponse.builder().build(), corrupted));

        assertThrows(PdfExtractionException.class, () -> handler.handleRequest(event, context));
        verifyNoInteractions(sqsClient);
    }

    @Test
    void propagatesS3ClientFailures() {
        S3Event event = createS3Event("pdf-uploads", "uploads/missing.pdf");
        when(s3Client.getObjectAsBytes(any(GetObjectRequest.class)))
                .thenThrow(S3Exception.builder().message("Access Denied").statusCode(403).build());

        assertThrows(S3Exception.class, () -> handler.handleRequest(event, context));
        verifyNoInteractions(sqsClient);
    }

    @Test
    void propagatesSqsClientFailures() throws Exception {
        byte[] pdfBytes = PdfMetadataExtractorTest.createSamplePdf(1, "Valid", "Author");
        S3Event event = createS3Event("pdf-uploads", "uploads/valid.pdf");

        when(s3Client.getObjectAsBytes(any(GetObjectRequest.class)))
                .thenReturn(ResponseBytes.fromByteArray(GetObjectResponse.builder().build(), pdfBytes));
        when(sqsClient.sendMessage(any(SendMessageRequest.class)))
                .thenThrow(SqsException.builder().message("Queue unavailable").statusCode(500).build());

        assertThrows(SqsException.class, () -> handler.handleRequest(event, context));
    }

    @Test
    void throwsWhenResultsQueueUrlIsMissing() {
        PdfProcessorHandler unconfigured = new PdfProcessorHandler(
                s3Client,
                sqsClient,
                new PdfMetadataExtractor(),
                key -> null
        );
        S3Event event = createS3Event("pdf-uploads", "uploads/sample.pdf");

        assertThrows(IllegalStateException.class, () -> unconfigured.handleRequest(event, context));
        verifyNoInteractions(s3Client, sqsClient);
    }

    @Test
    void normalizesLoopbackQueueUrlInsideLocalStackContainer() {
        String normalized = PdfProcessorHandler.resolveQueueUrl(
                "http://sqs.us-east-1.localhost.localstack.cloud:4566/000000000000/pdf-results-queue",
                "http://172.18.0.2:4566"
        );
        assertEquals("http://172.18.0.2:4566/000000000000/pdf-results-queue", normalized);

        String awsProdUrl = PdfProcessorHandler.resolveQueueUrl(
                "https://sqs.us-east-1.amazonaws.com/123456789012/pdf-results-queue",
                null
        );
        assertEquals("https://sqs.us-east-1.amazonaws.com/123456789012/pdf-results-queue", awsProdUrl);
    }

    private static S3Event createS3Event(String bucketName, String key) {
        S3BucketEntity bucket = new S3BucketEntity(bucketName, null, "arn:aws:s3:::" + bucketName);
        S3ObjectEntity object = new S3ObjectEntity(key, 128L, "etag", "1", "sequencer");
        S3Entity s3 = new S3Entity("configId", bucket, object, "1.0");
        S3EventNotificationRecord record = new S3EventNotificationRecord(
                "us-east-1",
                "ObjectCreated:Put",
                "aws:s3",
                "2026-12-05T12:00:00.000Z",
                "2.1",
                null,
                null,
                s3,
                null
        );
        return new S3Event(List.of(record));
    }
}
