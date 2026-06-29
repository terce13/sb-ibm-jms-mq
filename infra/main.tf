terraform {
  required_version = ">= 1.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# ------------------------------------------------------------------------------
# Variables
# ------------------------------------------------------------------------------

variable "aws_region" {
  description = "AWS region for all resources"
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Deployment environment (e.g. dev, staging, prod)"
  type        = string
  default     = "prod"
}

variable "lambda_jar_s3_bucket" {
  description = "S3 bucket containing the Lambda deployment artifact"
  type        = string
}

variable "lambda_jar_s3_key" {
  description = "S3 object key for the Lambda JAR (e.g. artifacts/sb-ibm-mq-1.0.0.jar)"
  type        = string
}

variable "lambda_memory_size" {
  description = "Lambda memory in MB"
  type        = number
  default     = 512
}

variable "lambda_timeout" {
  description = "Lambda timeout in seconds"
  type        = number
  default     = 30
}

variable "reserved_concurrent_executions" {
  description = "Reserved concurrent executions for the Lambda (throttle protection)"
  type        = number
  default     = 10
}

variable "sqs_message_retention_seconds" {
  description = "SQS message retention period in seconds (max 1209600 = 14 days)"
  type        = number
  default     = 1209600
}

variable "sqs_visibility_timeout_seconds" {
  description = "SQS visibility timeout — must be >= 6x Lambda timeout"
  type        = number
  default     = 180
}

# ------------------------------------------------------------------------------
# Data sources
# ------------------------------------------------------------------------------

data "aws_caller_identity" "current" {}

# ------------------------------------------------------------------------------
# KMS — customer-managed key for encryption-at-rest
# ------------------------------------------------------------------------------

resource "aws_kms_key" "notification" {
  description             = "CMK for notification-queue and Lambda encryption"
  enable_key_rotation     = true
  deletion_window_in_days = 30

  policy = jsonencode({
    Version = "2012-10-17"
    Id      = "notification-key-policy"
    Statement = [
      {
        Sid       = "AllowRootAccountFullAccess"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "AllowSQSServiceEncryptDecrypt"
        Effect    = "Allow"
        Principal = { Service = "sqs.amazonaws.com" }
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey"
        ]
        Resource = "*"
      },
      {
        Sid       = "AllowLambdaRoleDecrypt"
        Effect    = "Allow"
        Principal = { AWS = aws_iam_role.lambda_exec.arn }
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey"
        ]
        Resource = "*"
      }
    ]
  })

  tags = {
    Name        = "notification-cmk-${var.environment}"
    Environment = var.environment
  }
}

resource "aws_kms_alias" "notification" {
  name          = "alias/notification-${var.environment}"
  target_key_id = aws_kms_key.notification.key_id
}

# ------------------------------------------------------------------------------
# SQS — FIFO queue with content-based deduplication
# ------------------------------------------------------------------------------

resource "aws_sqs_queue" "notification" {
  name                        = "NOTIFICATION-Q-${var.environment}.fifo"
  fifo_queue                  = true
  content_based_deduplication = true

  visibility_timeout_seconds = var.sqs_visibility_timeout_seconds
  message_retention_seconds  = var.sqs_message_retention_seconds
  receive_wait_time_seconds  = 20

  kms_master_key_id                 = aws_kms_key.notification.arn
  kms_data_key_reuse_period_seconds = 300

  tags = {
    Name        = "notification-queue-${var.environment}"
    Environment = var.environment
  }
}

resource "aws_sqs_queue" "notification_dlq" {
  name                        = "NOTIFICATION-Q-DLQ-${var.environment}.fifo"
  fifo_queue                  = true
  content_based_deduplication = true

  message_retention_seconds = var.sqs_message_retention_seconds

  kms_master_key_id                 = aws_kms_key.notification.arn
  kms_data_key_reuse_period_seconds = 300

  tags = {
    Name        = "notification-dlq-${var.environment}"
    Environment = var.environment
  }
}

resource "aws_sqs_queue_redrive_policy" "notification" {
  queue_url = aws_sqs_queue.notification.id

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.notification_dlq.arn
    maxReceiveCount     = 3
  })
}

resource "aws_sqs_queue_redrive_allow_policy" "notification_dlq" {
  queue_url = aws_sqs_queue.notification_dlq.id

  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns   = [aws_sqs_queue.notification.arn]
  })
}

# SQS queue policy — restrict to same-account principals only
resource "aws_sqs_queue_policy" "notification" {
  queue_url = aws_sqs_queue.notification.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowSameAccountSendReceive"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
        Action = [
          "sqs:SendMessage",
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes"
        ]
        Resource = aws_sqs_queue.notification.arn
      },
      {
        Sid       = "DenyUnencryptedTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "sqs:*"
        Resource  = aws_sqs_queue.notification.arn
        Condition = {
          Bool = { "aws:SecureTransport" = "false" }
        }
      }
    ]
  })
}

# ------------------------------------------------------------------------------
# IAM — least-privilege Lambda execution role
# ------------------------------------------------------------------------------

resource "aws_iam_role" "lambda_exec" {
  name = "notification-lambda-exec-${var.environment}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "LambdaAssumeRole"
        Effect    = "Allow"
        Principal = { Service = "lambda.amazonaws.com" }
        Action    = "sts:AssumeRole"
      }
    ]
  })

  tags = {
    Name        = "notification-lambda-exec-${var.environment}"
    Environment = var.environment
  }
}

# CloudWatch Logs — scoped to the specific log group
resource "aws_iam_policy" "lambda_logging" {
  name        = "notification-lambda-logging-${var.environment}"
  description = "Allow Lambda to write to its own CloudWatch log group"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "CreateLogGroup"
        Effect   = "Allow"
        Action   = "logs:CreateLogGroup"
        Resource = "arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:*"
      },
      {
        Sid    = "WriteLogs"
        Effect = "Allow"
        Action = [
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/lambda/notification-sqs-handler-${var.environment}:*"
      }
    ]
  })
}

# SQS consumer — only the actions the Lambda event-source mapping needs
resource "aws_iam_policy" "lambda_sqs" {
  name        = "notification-lambda-sqs-${var.environment}"
  description = "Allow Lambda to consume from the notification FIFO queue"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ConsumeFromQueue"
        Effect = "Allow"
        Action = [
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes"
        ]
        Resource = aws_sqs_queue.notification.arn
      }
    ]
  })
}

# KMS — decrypt messages pulled from the encrypted queue
resource "aws_iam_policy" "lambda_kms" {
  name        = "notification-lambda-kms-${var.environment}"
  description = "Allow Lambda to decrypt SQS messages encrypted with the CMK"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "DecryptQueueMessages"
        Effect = "Allow"
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey"
        ]
        Resource = aws_kms_key.notification.arn
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "lambda_logging" {
  role       = aws_iam_role.lambda_exec.name
  policy_arn = aws_iam_policy.lambda_logging.arn
}

resource "aws_iam_role_policy_attachment" "lambda_sqs" {
  role       = aws_iam_role.lambda_exec.name
  policy_arn = aws_iam_policy.lambda_sqs.arn
}

resource "aws_iam_role_policy_attachment" "lambda_kms" {
  role       = aws_iam_role.lambda_exec.name
  policy_arn = aws_iam_policy.lambda_kms.arn
}

# ------------------------------------------------------------------------------
# Lambda function
# ------------------------------------------------------------------------------

resource "aws_lambda_function" "notification_handler" {
  function_name = "notification-sqs-handler-${var.environment}"
  description   = "Processes notification messages from the FIFO SQS queue"

  s3_bucket = var.lambda_jar_s3_bucket
  s3_key    = var.lambda_jar_s3_key

  handler = "com.sm.handler.NotificationSqsHandler::handleRequest"
  runtime = "java17"

  memory_size = var.lambda_memory_size
  timeout     = var.lambda_timeout

  reserved_concurrent_executions = var.reserved_concurrent_executions

  role = aws_iam_role.lambda_exec.arn

  environment {
    variables = {
      ENVIRONMENT = var.environment
    }
  }

  kms_key_arn = aws_kms_key.notification.arn

  tracing_config {
    mode = "Active"
  }

  tags = {
    Name        = "notification-sqs-handler-${var.environment}"
    Environment = var.environment
  }
}

# ------------------------------------------------------------------------------
# SQS → Lambda event source mapping
# ------------------------------------------------------------------------------

resource "aws_lambda_event_source_mapping" "sqs_trigger" {
  event_source_arn = aws_sqs_queue.notification.arn
  function_name    = aws_lambda_function.notification_handler.arn

  batch_size                         = 10
  maximum_batching_window_in_seconds = 5

  enabled = true
}

# ------------------------------------------------------------------------------
# Outputs
# ------------------------------------------------------------------------------

output "sqs_queue_url" {
  description = "URL of the notification FIFO queue"
  value       = aws_sqs_queue.notification.url
}

output "sqs_queue_arn" {
  description = "ARN of the notification FIFO queue"
  value       = aws_sqs_queue.notification.arn
}

output "sqs_dlq_url" {
  description = "URL of the dead-letter FIFO queue"
  value       = aws_sqs_queue.notification_dlq.url
}

output "lambda_function_arn" {
  description = "ARN of the notification Lambda function"
  value       = aws_lambda_function.notification_handler.arn
}

output "lambda_execution_role_arn" {
  description = "ARN of the Lambda execution IAM role"
  value       = aws_iam_role.lambda_exec.arn
}

output "kms_key_arn" {
  description = "ARN of the customer-managed KMS key"
  value       = aws_kms_key.notification.arn
}
