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
