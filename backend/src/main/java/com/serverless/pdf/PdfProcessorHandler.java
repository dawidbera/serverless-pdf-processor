package com.serverless.pdf;

import com.amazonaws.services.lambda.runtime.Context;
import com.amazonaws.services.lambda.runtime.RequestHandler;
import com.amazonaws.services.lambda.runtime.events.S3Event;
import com.amazonaws.services.lambda.runtime.events.models.s3.S3EventNotification.S3EventNotificationRecord;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import software.amazon.awssdk.core.ResponseBytes;
import software.amazon.awssdk.http.urlconnection.UrlConnectionHttpClient;
import software.amazon.awssdk.regions.Region;
import software.amazon.awssdk.services.s3.S3Client;
import software.amazon.awssdk.services.s3.S3ClientBuilder;
import software.amazon.awssdk.services.s3.model.GetObjectRequest;
import software.amazon.awssdk.services.s3.model.GetObjectResponse;
import software.amazon.awssdk.services.sqs.SqsClient;
import software.amazon.awssdk.services.sqs.SqsClientBuilder;
import software.amazon.awssdk.services.sqs.model.SendMessageRequest;

import java.net.URI;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.List;
import java.util.function.Function;

/**
 * AWS Lambda handler triggered by S3 ObjectCreated events for PDF uploads.
 * Downloads each PDF object, extracts metadata via {@link PdfMetadataExtractor},
 * and publishes a JSON {@link PdfReport} to the configured SQS Results queue.
 */
public class PdfProcessorHandler implements RequestHandler<S3Event, String> {

    private static final Logger LOG = LoggerFactory.getLogger(PdfProcessorHandler.class);
    private static final ObjectMapper OBJECT_MAPPER = new ObjectMapper();

    static final String ENV_RESULTS_QUEUE_URL = "RESULTS_QUEUE_URL";
    static final String ENV_AWS_ENDPOINT_URL = "AWS_ENDPOINT_URL";
    static final String ENV_LOCALSTACK_HOSTNAME = "LOCALSTACK_HOSTNAME";
    static final String ENV_AWS_REGION = "AWS_REGION";

    private final S3Client s3Client;
    private final SqsClient sqsClient;
    private final PdfMetadataExtractor metadataExtractor;
    private final Function<String, String> envLookup;

    /**
     * Default constructor invoked by the AWS Lambda runtime.
     * Configures AWS SDK v2 clients using LocalStack endpoint overrides when present.
     */
    public PdfProcessorHandler() {
        this(System::getenv);
    }

    private PdfProcessorHandler(Function<String, String> envLookup) {
        this(
                buildS3Client(envLookup),
                buildSqsClient(envLookup),
                new PdfMetadataExtractor(),
                envLookup
        );
    }

    /**
     * Dependency-injected constructor for unit testing.
     *
     * @param s3Client          S3 client used to download PDF objects
     * @param sqsClient         SQS client used to publish JSON reports
     * @param metadataExtractor PDF metadata extractor
     * @param envLookup         environment variable lookup function
     */
    public PdfProcessorHandler(
            S3Client s3Client,
            SqsClient sqsClient,
            PdfMetadataExtractor metadataExtractor,
            Function<String, String> envLookup
    ) {
        this.s3Client = s3Client;
        this.sqsClient = sqsClient;
        this.metadataExtractor = metadataExtractor;
        this.envLookup = envLookup;
    }

    /**
     * Processes each S3 event record and sends a JSON summary report to SQS.
     * Any S3, PDF parsing, serialization, or SQS error is propagated as a {@link RuntimeException}
     * so AWS Lambda can perform configured retries and route persistent failures to the DLQ.
     *
     * @param event   incoming S3 event notification
     * @param context Lambda execution context (may be null in unit tests)
     * @return human-readable processing summary
     */
    @Override
    public String handleRequest(S3Event event, Context context) {
        if (event == null) {
            throw new IllegalArgumentException("S3Event must not be null");
        }

        String rawQueueUrl = envLookup.apply(ENV_RESULTS_QUEUE_URL);
        if (rawQueueUrl == null || rawQueueUrl.isBlank()) {
            throw new IllegalStateException(ENV_RESULTS_QUEUE_URL + " environment variable must be set");
        }

        String queueUrl = resolveQueueUrl(rawQueueUrl.trim(), resolveEndpointUrl(envLookup));
        List<S3EventNotificationRecord> records = event.getRecords();
        if (records == null || records.isEmpty()) {
            log(context, "Received S3Event with 0 records");
            return "Processed 0 PDF file(s)";
        }

        int processedCount = 0;
        for (S3EventNotificationRecord record : records) {
            processRecord(record, queueUrl, context);
            processedCount++;
        }

        String summary = "Processed " + processedCount + " PDF file(s)";
        log(context, summary);
        return summary;
    }

    private void processRecord(S3EventNotificationRecord record, String queueUrl, Context context) {
        if (record == null || record.getS3() == null
                || record.getS3().getBucket() == null
                || record.getS3().getObject() == null) {
            throw new IllegalArgumentException("Malformed S3 event record: missing bucket or object metadata");
        }

        String bucket = record.getS3().getBucket().getName();
        String rawKey = record.getS3().getObject().getKey();
        if (bucket == null || bucket.isBlank() || rawKey == null || rawKey.isBlank()) {
            throw new IllegalArgumentException("Malformed S3 event record: bucket or key is blank");
        }

        String decodedKey = URLDecoder.decode(rawKey, StandardCharsets.UTF_8);
        log(context, "Fetching s3://" + bucket + "/" + decodedKey);

        ResponseBytes<GetObjectResponse> objectBytes = s3Client.getObjectAsBytes(
                GetObjectRequest.builder()
                        .bucket(bucket)
                        .key(decodedKey)
                        .build()
        );
        byte[] pdfBytes = objectBytes.asByteArray();

        PdfMetadata metadata = metadataExtractor.extract(pdfBytes);

        PdfReport report = new PdfReport(
                bucket,
                decodedKey,
                pdfBytes.length,
                metadata.pageCount(),
                metadata.title(),
                metadata.author(),
                Instant.now().toString(),
                "PROCESSED"
        );

        String payload = serializeReport(report);
        sqsClient.sendMessage(
                SendMessageRequest.builder()
                        .queueUrl(queueUrl)
                        .messageBody(payload)
                        .build()
        );
        log(context, "Published report for s3://" + bucket + "/" + decodedKey
                + " (pages=" + metadata.pageCount() + ") to SQS");
    }

    private static String serializeReport(PdfReport report) {
        try {
            return OBJECT_MAPPER.writeValueAsString(report);
        } catch (JsonProcessingException ex) {
            throw new IllegalStateException("Failed to serialize PdfReport to JSON", ex);
        }
    }

    /**
     * Rewrites loopback queue URLs (e.g. localhost created by Terraform) to the active
     * LocalStack endpoint inside the Lambda execution container.
     */
    static String resolveQueueUrl(String queueUrl, String endpointUrl) {
        if (endpointUrl == null || endpointUrl.isBlank()) {
            return queueUrl;
        }
        try {
            URI queueUri = URI.create(queueUrl);
            String host = queueUri.getHost();
            if (host != null && (host.equals("localhost")
                    || host.equals("127.0.0.1")
                    || host.endsWith(".localhost.localstack.cloud"))) {
                URI endpointUri = URI.create(endpointUrl);
                String path = queueUri.getRawPath() != null ? queueUri.getRawPath() : "";
                return new URI(
                        endpointUri.getScheme(),
                        endpointUri.getAuthority(),
                        path,
                        queueUri.getRawQuery(),
                        null
                ).toString();
            }
        } catch (Exception ex) {
            LOG.warn("Unable to normalize SQS queue URL '{}', using original value", queueUrl, ex);
        }
        return queueUrl;
    }

    static String resolveEndpointUrl(Function<String, String> envLookup) {
        String explicit = envLookup.apply(ENV_AWS_ENDPOINT_URL);
        if (explicit != null && !explicit.isBlank()) {
            return explicit.trim();
        }
        String localstackHost = envLookup.apply(ENV_LOCALSTACK_HOSTNAME);
        if (localstackHost != null && !localstackHost.isBlank()) {
            return "http://" + localstackHost.trim() + ":4566";
        }
        return null;
    }

    private static Region resolveRegion(Function<String, String> envLookup) {
        String region = envLookup.apply(ENV_AWS_REGION);
        return (region != null && !region.isBlank()) ? Region.of(region.trim()) : Region.US_EAST_1;
    }

    private static S3Client buildS3Client(Function<String, String> envLookup) {
        S3ClientBuilder builder = S3Client.builder()
                .region(resolveRegion(envLookup))
                .httpClient(UrlConnectionHttpClient.create());

        String endpoint = resolveEndpointUrl(envLookup);
        if (endpoint != null) {
            builder.endpointOverride(URI.create(endpoint))
                    .forcePathStyle(true);
        }
        return builder.build();
    }

    private static SqsClient buildSqsClient(Function<String, String> envLookup) {
        SqsClientBuilder builder = SqsClient.builder()
                .region(resolveRegion(envLookup))
                .httpClient(UrlConnectionHttpClient.create());

        String endpoint = resolveEndpointUrl(envLookup);
        if (endpoint != null) {
            builder.endpointOverride(URI.create(endpoint));
        }
        return builder.build();
    }

    private static void log(Context context, String message) {
        LOG.info(message);
        if (context != null && context.getLogger() != null) {
            context.getLogger().log(message + System.lineSeparator());
        }
    }
}
