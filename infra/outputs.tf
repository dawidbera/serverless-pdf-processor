output "uploads_bucket_name" {
  description = "Name of the S3 bucket receiving PDF uploads."
  value       = aws_s3_bucket.uploads.id
}

output "uploads_bucket_arn" {
  description = "ARN of the S3 bucket receiving PDF uploads."
  value       = aws_s3_bucket.uploads.arn
}

output "artifacts_bucket_name" {
  description = "Name of the S3 bucket storing Lambda artifacts."
  value       = aws_s3_bucket.artifacts.id
}

output "artifacts_bucket_arn" {
  description = "ARN of the S3 bucket storing Lambda artifacts."
  value       = aws_s3_bucket.artifacts.arn
}

output "results_queue_url" {
  description = "URL of the SQS queue receiving PDF processing results."
  value       = aws_sqs_queue.results.url
}

output "results_queue_arn" {
  description = "ARN of the SQS queue receiving PDF processing results."
  value       = aws_sqs_queue.results.arn
}

output "dlq_url" {
  description = "URL of the SQS Dead Letter Queue."
  value       = aws_sqs_queue.dlq.url
}

output "dlq_arn" {
  description = "ARN of the SQS Dead Letter Queue."
  value       = aws_sqs_queue.dlq.arn
}

output "lambda_function_name" {
  description = "Name of the deployed PDF processor Lambda function."
  value       = aws_lambda_function.pdf_processor.function_name
}

output "lambda_function_arn" {
  description = "ARN of the deployed PDF processor Lambda function."
  value       = aws_lambda_function.pdf_processor.arn
}

output "lambda_role_arn" {
  description = "ARN of the IAM execution role attached to the Lambda function."
  value       = aws_iam_role.lambda_exec.arn
}
