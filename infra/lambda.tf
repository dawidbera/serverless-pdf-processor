resource "aws_s3_object" "lambda_package" {
  bucket = aws_s3_bucket.artifacts.id
  key    = var.lambda_artifact_key
  source = var.lambda_jar_path
  etag   = fileexists(var.lambda_jar_path) ? filemd5(var.lambda_jar_path) : null
}

resource "aws_cloudwatch_log_group" "lambda_logs" {
  name              = "/aws/lambda/${var.lambda_function_name}"
  retention_in_days = 7

  tags = {
    Project     = "serverless-pdf-processor"
    Environment = var.environment
  }
}

resource "aws_lambda_function" "pdf_processor" {
  function_name    = var.lambda_function_name
  role             = aws_iam_role.lambda_exec.arn
  runtime          = "java21"
  handler          = "com.serverless.pdf.PdfProcessorHandler::handleRequest"
  s3_bucket        = aws_s3_bucket.artifacts.id
  s3_key           = aws_s3_object.lambda_package.key
  source_code_hash = fileexists(var.lambda_jar_path) ? filebase64sha256(var.lambda_jar_path) : null
  memory_size      = var.lambda_memory_mb
  timeout          = var.lambda_timeout_seconds

  dead_letter_config {
    target_arn = aws_sqs_queue.dlq.arn
  }

  environment {
    variables = {
      RESULTS_QUEUE_URL = aws_sqs_queue.results.url
    }
  }

  depends_on = [
    aws_iam_role_policy.lambda_policy,
    aws_cloudwatch_log_group.lambda_logs
  ]

  tags = {
    Project     = "serverless-pdf-processor"
    Environment = var.environment
  }
}

resource "aws_lambda_function_event_invoke_config" "pdf_processor_async" {
  function_name                = aws_lambda_function.pdf_processor.function_name
  maximum_retry_attempts       = var.lambda_max_retry_attempts
  maximum_event_age_in_seconds = 300

  destination_config {
    on_failure {
      destination = aws_sqs_queue.dlq.arn
    }
  }
}

resource "aws_lambda_permission" "allow_s3" {
  statement_id  = "AllowExecutionFromS3Bucket"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.pdf_processor.function_name
  principal     = "s3.amazonaws.com"
  source_arn    = aws_s3_bucket.uploads.arn
}

resource "aws_s3_bucket_notification" "pdf_upload_trigger" {
  bucket = aws_s3_bucket.uploads.id

  lambda_function {
    lambda_function_arn = aws_lambda_function.pdf_processor.arn
    events              = ["s3:ObjectCreated:*"]
    filter_prefix       = var.uploads_prefix
    filter_suffix       = var.uploads_suffix
  }

  depends_on = [aws_lambda_permission.allow_s3]
}
