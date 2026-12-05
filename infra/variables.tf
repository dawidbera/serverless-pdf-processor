variable "aws_region" {
  description = "AWS region used by the provider and LocalStack."
  type        = string
  default     = "us-east-1"
}

variable "aws_endpoint_url" {
  description = "LocalStack endpoint URL. Set to empty string when targeting real AWS."
  type        = string
  default     = "http://localhost:4566"
}

variable "aws_access_key" {
  description = "Dummy AWS access key ID for LocalStack."
  type        = string
  default     = "test"
}

variable "aws_secret_key" {
  description = "Dummy AWS secret access key for LocalStack."
  type        = string
  default     = "test"
}

variable "use_localstack" {
  description = "Enable LocalStack-compatible provider flags and path-style S3 URLs."
  type        = bool
  default     = true
}

variable "uploads_bucket_name" {
  description = "Name of the S3 bucket receiving uploaded PDF files."
  type        = string
  default     = "pdf-uploads"
}

variable "artifacts_bucket_name" {
  description = "Name of the S3 bucket storing Lambda deployment artifacts."
  type        = string
  default     = "lambda-artifacts"
}

variable "results_queue_name" {
  description = "Name of the SQS queue receiving successful PDF processing reports."
  type        = string
  default     = "pdf-results-queue"
}

variable "dlq_name" {
  description = "Name of the SQS Dead Letter Queue for failed Lambda invocations."
  type        = string
  default     = "pdf-dlq"
}

variable "environment" {
  description = "Deployment environment label applied to resource tags."
  type        = string
  default     = "local"
}

variable "lambda_function_name" {
  description = "Name of the PDF processor AWS Lambda function."
  type        = string
  default     = "pdf-processor"
}

variable "lambda_jar_path" {
  description = "Path to the shaded Lambda deployment JAR relative to the infra directory."
  type        = string
  default     = "../backend/target/pdf-processor-lambda.jar"
}

variable "lambda_artifact_key" {
  description = "S3 object key for storing the Lambda JAR in the artifacts bucket."
  type        = string
  default     = "lambda/pdf-processor-lambda.jar"
}

variable "lambda_timeout_seconds" {
  description = "Lambda execution timeout in seconds."
  type        = number
  default     = 30
}

variable "lambda_memory_mb" {
  description = "Memory allocated to the Lambda function in MB."
  type        = number
  default     = 512
}

variable "lambda_max_retry_attempts" {
  description = "Maximum asynchronous invocation retry attempts before routing to the DLQ."
  type        = number
  default     = 2
}

variable "uploads_prefix" {
  description = "S3 key prefix filter for triggering the PDF processor Lambda."
  type        = string
  default     = "uploads/"
}

variable "uploads_suffix" {
  description = "S3 key suffix filter for triggering the PDF processor Lambda."
  type        = string
  default     = ".pdf"
}
