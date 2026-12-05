provider "aws" {
  region                      = var.aws_region
  access_key                  = var.aws_access_key
  secret_key                  = var.aws_secret_key
  s3_use_path_style           = var.use_localstack
  skip_credentials_validation = var.use_localstack
  skip_metadata_api_check     = var.use_localstack
  skip_requesting_account_id  = var.use_localstack

  endpoints {
    s3             = var.use_localstack && var.aws_endpoint_url != "" ? var.aws_endpoint_url : null
    sqs            = var.use_localstack && var.aws_endpoint_url != "" ? var.aws_endpoint_url : null
    lambda         = var.use_localstack && var.aws_endpoint_url != "" ? var.aws_endpoint_url : null
    iam            = var.use_localstack && var.aws_endpoint_url != "" ? var.aws_endpoint_url : null
    sts            = var.use_localstack && var.aws_endpoint_url != "" ? var.aws_endpoint_url : null
    cloudwatchlogs = var.use_localstack && var.aws_endpoint_url != "" ? var.aws_endpoint_url : null
  }
}
