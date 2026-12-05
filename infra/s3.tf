resource "aws_s3_bucket" "uploads" {
  bucket        = var.uploads_bucket_name
  force_destroy = true

  tags = {
    Project     = "serverless-pdf-processor"
    Environment = var.environment
    Role        = "input-uploads"
  }
}

resource "aws_s3_bucket" "artifacts" {
  bucket        = var.artifacts_bucket_name
  force_destroy = true

  tags = {
    Project     = "serverless-pdf-processor"
    Environment = var.environment
    Role        = "lambda-artifacts"
  }
}
