resource "aws_sqs_queue" "results" {
  name                       = var.results_queue_name
  visibility_timeout_seconds = 60
  message_retention_seconds  = 86400

  tags = {
    Project     = "serverless-pdf-processor"
    Environment = var.environment
    Role        = "processing-results"
  }
}

resource "aws_sqs_queue" "dlq" {
  name                      = var.dlq_name
  message_retention_seconds = 1209600

  tags = {
    Project     = "serverless-pdf-processor"
    Environment = var.environment
    Role        = "dead-letter-queue"
  }
}
