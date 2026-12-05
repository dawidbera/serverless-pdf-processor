# Serverless Event-Driven PDF Processor

An asynchronous, event-driven PDF processing pipeline built with **AWS Lambda (Java 21)**, **Amazon S3**, **Amazon SQS** (Results queue + Dead Letter Queue), **Terraform**, and **LocalStack**.

![Serverless PDF Processor Demo](docs/assets/demo.gif)

## Architecture Overview

When a PDF file is uploaded under the `uploads/` prefix in the input S3 bucket (`pdf-uploads`), S3 emits an `s3:ObjectCreated:*` notification that invokes the Java 21 Lambda function (`pdf-processor`) asynchronously:

1. **Valid PDF flow:** The Lambda handler downloads the object bytes using AWS SDK v2 `S3Client`, extracts page count and document metadata (`title`, `author`) with Apache PDFBox, and publishes a JSON `PdfReport` message to `pdf-results-queue`.
2. **Failure & DLQ flow:** Empty or corrupted PDFs raise `PdfExtractionException`. The exception propagates out of `PdfProcessorHandler::handleRequest`, triggering AWS Lambda's configured asynchronous retry policy (`maximum_retry_attempts = 2`) before routing the failure envelope (`requestContext`, `requestPayload`, `responsePayload`) to `pdf-dlq`.

```mermaid
flowchart LR
    Client["Client / AWS CLI"] -->|"PutObject uploads/*.pdf"| UploadsBucket["S3: pdf-uploads"]
    ArtifactsBucket["S3: lambda-artifacts"] -->|"Deployment JAR"| LambdaFn["AWS Lambda: pdf-processor (Java 21)"]
    UploadsBucket -->|"s3:ObjectCreated:* (prefix=uploads/, suffix=.pdf)"| LambdaFn
    LambdaFn -->|"GetObject"| UploadsBucket
    LambdaFn -->|"SendMessage (PdfReport JSON)"| ResultsQueue["SQS: pdf-results-queue"]
    LambdaFn -->|"OnFailure after 2 retries"| DlqQueue["SQS: pdf-dlq"]
    LambdaFn -->|"Execution Logs"| Logs["CloudWatch Logs"]
    IAM["IAM Role: pdf-processor-exec-role"] -.->|"Permissions"| LambdaFn
```

### Processing & Failure Sequence

```mermaid
sequenceDiagram
    autonumber
    actor User as Uploader
    participant S3 as S3 (pdf-uploads)
    participant Lambda as Lambda (pdf-processor)
    participant SQS as SQS (pdf-results-queue)
    participant DLQ as SQS (pdf-dlq)

    rect rgb(235, 248, 240)
        Note over User,SQS: Happy Path — Valid PDF
        User->>S3: PutObject uploads/sample.pdf
        S3-->>Lambda: Async Event (ObjectCreated)
        Lambda->>S3: GetObject uploads/sample.pdf
        S3-->>Lambda: PDF bytes
        Lambda->>Lambda: PdfMetadataExtractor.extract(bytes)
        Lambda->>SQS: SendMessage (PdfReport JSON, status=PROCESSED)
    end

    rect rgb(253, 238, 238)
        Note over User,DLQ: Failure Path — Corrupted PDF
        User->>S3: PutObject uploads/corrupted.pdf
        S3-->>Lambda: Async Event (ObjectCreated)
        loop Initial attempt + 2 async retries
            Lambda->>S3: GetObject uploads/corrupted.pdf
            S3-->>Lambda: Corrupted bytes
            Lambda->>Lambda: PdfMetadataExtractor throws PdfExtractionException
        end
        Lambda-->>DLQ: Route failure envelope (RetriesExhausted)
    end
```

## Repository Structure

```text
.
├── backend/
│   ├── pom.xml
│   └── src/
│       ├── main/java/com/serverless/pdf/
│       │   ├── PdfExtractionException.java
│       │   ├── PdfMetadata.java
│       │   ├── PdfMetadataExtractor.java
│       │   ├── PdfProcessorHandler.java
│       │   └── PdfReport.java
│       └── test/java/com/serverless/pdf/
│           ├── PdfMetadataExtractorTest.java
│           └── PdfProcessorHandlerTest.java
├── docs/
│   ├── assets/demo.gif
│   └── vhs/demo.tape
├── infra/
│   ├── iam.tf
│   ├── lambda.tf
│   ├── outputs.tf
│   ├── providers.tf
│   ├── s3.tf
│   ├── sqs.tf
│   ├── terraform.tfvars.example
│   ├── variables.tf
│   └── versions.tf
├── scripts/
│   ├── generate_demo_pdf.py
│   └── verify_e2e.sh
├── .env.example
├── docker-compose.yml
└── Makefile
```

## Prerequisites

- **Docker** and **Docker Compose** (LocalStack mounts `/var/run/docker.sock` to execute Lambda containers)
- **Java 21** and **Maven 3.8+**
- **Terraform 1.5+**
- **AWS CLI v2** and **Python 3** (used by `scripts/verify_e2e.sh`)

## Quickstart (LocalStack)

1. Copy the non-secret environment template if needed:

   ```bash
   cp .env.example .env
   ```

2. Start LocalStack (`s3`, `lambda`, `sqs`, `iam`, `logs`, `sts`):

   ```bash
   make up
   ```

3. Build the shaded Lambda JAR and apply Terraform infrastructure:

   ```bash
   make deploy
   ```

4. Upload a sample PDF and read the report from `pdf-results-queue`:

   ```bash
   python3 scripts/generate_demo_pdf.py /tmp/sample.pdf
   aws --endpoint-url http://127.0.0.1:4566 s3 cp /tmp/sample.pdf s3://pdf-uploads/uploads/sample.pdf
   RESULTS_URL=$(terraform -chdir=infra output -raw results_queue_url)
   aws --endpoint-url http://127.0.0.1:4566 sqs receive-message --queue-url "$RESULTS_URL" --wait-time-seconds 10
   ```

5. Tear down resources and stop LocalStack when finished:

   ```bash
   make destroy
   make down
   ```

> [!NOTE]
> If host port `4566` is already occupied, override `LOCALSTACK_PORT` (for example `LOCALSTACK_PORT=14566 make up`) and set `AWS_ENDPOINT_URL=http://127.0.0.1:14566`. The `scripts/verify_e2e.sh` script detects an occupied `4566` port automatically.

## Contracts & Payloads

### Lambda Entrypoint

- **Handler:** `com.serverless.pdf.PdfProcessorHandler::handleRequest`
- **Signature:** `RequestHandler<S3Event, String>`
- **Environment variables:**
  - `RESULTS_QUEUE_URL` (required): Target SQS queue URL for `PdfReport` JSON messages.
  - `AWS_ENDPOINT_URL` / `LOCALSTACK_HOSTNAME` (optional): Automatically resolved inside LocalStack Lambda containers; unset in real AWS.
  - `AWS_REGION` (optional, defaults to `us-east-1`).

### SQS Results Message (`PdfReport`)

```json
{
  "bucket": "pdf-uploads",
  "key": "uploads/sample.pdf",
  "sizeBytes": 527,
  "pageCount": 2,
  "title": "E2E Sample PDF",
  "author": "Verify Script",
  "processedAt": "2026-12-05T13:38:39.156571220Z",
  "status": "PROCESSED"
}
```

### SQS Dead Letter Queue Message (`pdf-dlq`)

Configured via `aws_lambda_function_event_invoke_config` (`maximum_retry_attempts = 2`, `destination_config.on_failure.destination = aws_sqs_queue.dlq.arn`). After 3 failed attempts (1 initial + 2 retries), Lambda delivers an asynchronous failure envelope:

```json
{
  "version": "1.0",
  "timestamp": "2026-12-05T13:37:28.213Z",
  "requestContext": {
    "requestId": "ba1ad6b5-fcfc-4a01-a004-bd03e7f5351e",
    "functionArn": "arn:aws:lambda:us-east-1:000000000000:function:pdf-processor:$LATEST",
    "condition": "RetriesExhausted",
    "approximateInvokeCount": 3
  },
  "requestPayload": {
    "Records": [
      {
        "eventName": "ObjectCreated:Put",
        "s3": {
          "bucket": { "name": "pdf-uploads" },
          "object": { "key": "uploads/corrupted.pdf", "size": 9 }
        }
      }
    ]
  },
  "responseContext": {
    "statusCode": 200,
    "executedVersion": "$LATEST",
    "functionError": "Unhandled"
  },
  "responsePayload": {
    "errorMessage": "Failed to parse PDF document: Error: End-of-File, expected line at offset 9",
    "errorType": "com.serverless.pdf.PdfExtractionException"
  }
}
```

## Terraform Resources (`infra/`)

| File | Resources | Purpose |
| :--- | :--- | :--- |
| `versions.tf` / `providers.tf` | Terraform `>= 1.5.0`, `hashicorp/aws ~> 5.0` | LocalStack endpoint overrides and path-style S3 access |
| `s3.tf` | `aws_s3_bucket.uploads`, `aws_s3_bucket.artifacts` | Input PDF bucket (`pdf-uploads`) and deployment artifact bucket (`lambda-artifacts`) |
| `sqs.tf` | `aws_sqs_queue.results`, `aws_sqs_queue.dlq` | Processing results queue and failure DLQ |
| `iam.tf` | `aws_iam_role.lambda_exec`, `aws_iam_role_policy.lambda_policy` | Least-privilege `s3:GetObject`, `sqs:SendMessage`, and CloudWatch Logs permissions |
| `lambda.tf` | `aws_s3_object.lambda_package`, `aws_lambda_function.pdf_processor`, `aws_lambda_function_event_invoke_config.pdf_processor_async`, `aws_lambda_permission.allow_s3`, `aws_s3_bucket_notification.pdf_upload_trigger`, `aws_cloudwatch_log_group.lambda_logs` | JAR upload, Java 21 Lambda, S3 event trigger (`uploads/*.pdf`), and 2-retry DLQ routing |

## Verification

| Check | Command | What It Verifies |
| :--- | :--- | :--- |
| Unit tests & fat JAR | `make test` / `make build` | `PdfMetadataExtractorTest` (4 tests) and `PdfProcessorHandlerTest` (6 tests), plus `maven-shade-plugin` packaging |
| Terraform checks | `make validate` | `terraform fmt -check -recursive`, `terraform init -backend=false`, and `terraform validate` |
| Full E2E suite | `make verify-e2e` | LocalStack startup, Terraform apply, valid 2-page PDF -> `pdf-results-queue`, and corrupted PDF -> 2 retries -> `pdf-dlq` |

Re-render the terminal demo GIF (requires `vhs`):

```bash
vhs docs/vhs/demo.tape
```
