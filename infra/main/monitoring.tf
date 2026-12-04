# Monitoring and audit:
# - an SNS topic, encrypted with its own KMS key, that emails alerts to the
#   administrator;
# - CloudWatch metric filters that count security events in the Rails log,
#   and alarms on them and on the load balancer's error and health metrics;
# - one S3 bucket for the CloudTrail audit log and the load balancer's
#   access logs;
# - a CloudTrail trail, encrypted with its own KMS key, that records every AWS
#   API call in the account.

variable "alert_email" {
  description = "Email address that receives the alerts. Not stored in the code; pass it with -var or the TF_VAR_alert_email environment variable."
  type        = string
}

data "aws_caller_identity" "current" {}

# ---------------------------------------------------------------------------
# Alert delivery
# ---------------------------------------------------------------------------

# Encrypts the alert topic. A customer-managed key is needed because
# CloudWatch alarms can publish to an encrypted topic only if the key policy
# lets cloudwatch.amazonaws.com use the key; an AWS-managed key cannot allow it.
resource "aws_kms_key" "alerts" {
  description         = "Encrypts the litepress-alerts SNS topic"
  enable_key_rotation = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AccountAdministers"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "CloudWatchAlarmsPublish"
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = ["kms:Decrypt", "kms:GenerateDataKey*"]
        Resource  = "*"
      }
    ]
  })
}

resource "aws_sns_topic" "alerts" {
  name              = "litepress-alerts"
  kms_master_key_id = aws_kms_key.alerts.arn
}

# AWS sends a confirmation email; alerts arrive only after the link in it
# is clicked.
resource "aws_sns_topic_subscription" "alerts_email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# ---------------------------------------------------------------------------
# Security signals from the Rails log
# ---------------------------------------------------------------------------

# Each metric filter counts matching lines in the app log; each alarm emails
# the topic when the count in one minute reaches its threshold.
locals {
  log_alarms = {
    failed-logins = {
      pattern   = "?\"ID token rejected\" ?\"Token exchange failed\""
      threshold = 10
      meaning   = "Rejected login callbacks: possible forged or replayed login"
    }
    forbidden = {
      pattern   = "\"Completed 403\""
      threshold = 20
      meaning   = "HTTP 403 responses: possible probing of authorization"
    }
    unauthorized = {
      pattern   = "\"Completed 401\""
      threshold = 20
      meaning   = "HTTP 401 responses: possible guessing of API client secrets"
    }
  }
}

resource "aws_cloudwatch_log_metric_filter" "security" {
  for_each = local.log_alarms

  name           = "litepress-${each.key}"
  log_group_name = aws_cloudwatch_log_group.app.name
  pattern        = each.value.pattern

  # a metric name from the log_alarms map, not a secret
  # nosemgrep: plaintext-secret-env
  metric_transformation {
    name          = each.key
    namespace     = "Litepress"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "security" {
  for_each = local.log_alarms

  alarm_name          = "litepress-${each.key}"
  alarm_description   = each.value.meaning
  namespace           = "Litepress"
  metric_name         = each.key
  statistic           = "Sum"
  period              = 60
  evaluation_periods  = 1
  threshold           = each.value.threshold
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]

  depends_on = [aws_cloudwatch_log_metric_filter.security]
}

# ---------------------------------------------------------------------------
# Errors and health from the load balancer
# ---------------------------------------------------------------------------

resource "aws_cloudwatch_metric_alarm" "server_errors" {
  alarm_name          = "litepress-server-errors"
  alarm_description   = "The app answered with HTTP 5xx errors"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "HTTPCode_Target_5XX_Count"
  dimensions          = { LoadBalancer = aws_lb.app.arn_suffix }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 5
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}

resource "aws_cloudwatch_metric_alarm" "unhealthy" {
  alarm_name        = "litepress-unhealthy"
  alarm_description = "An app container fails the /up health check"
  namespace         = "AWS/ApplicationELB"
  metric_name       = "UnHealthyHostCount"
  dimensions = {
    LoadBalancer = aws_lb.app.arn_suffix
    TargetGroup  = aws_lb_target_group.app.arn_suffix
  }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 3
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}

# ---------------------------------------------------------------------------
# Log bucket: CloudTrail under cloudtrail/, load balancer under alb/
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "logs" {
  bucket = "litepress-logs-${data.aws_caller_identity.current.account_id}"

  # Lets tofu destroy delete the bucket even when it holds logs.
  force_destroy = true
}

resource "aws_s3_bucket_ownership_controls" "logs" {
  bucket = aws_s3_bucket.logs.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "logs" {
  bucket = aws_s3_bucket.logs.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Load balancer access logs support only S3-managed encryption (SSE-S3).
# Accepted (AWS-0132): a CMK is not possible here; the CloudTrail files in
# this bucket are encrypted with their own CMK (aws_kms_key.cloudtrail).
#trivy:ignore:AWS-0132:exp:2027-06-01
resource "aws_s3_bucket_server_side_encryption_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id

  rule {
    id     = "expire-logs"
    status = "Enabled"

    filter {}

    expiration {
      days = 90
    }
  }
}

# The AWS account that delivers load balancer logs in this region.
data "aws_elb_service_account" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  trail_name = "litepress"
  trail_arn  = "arn:aws:cloudtrail:${var.region}:${local.account_id}:trail/${local.trail_name}"
}

data "aws_iam_policy_document" "logs_bucket" {
  statement {
    sid       = "CloudTrailCheckAcl"
    actions   = ["s3:GetBucketAcl"]
    resources = [aws_s3_bucket.logs.arn]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }

  statement {
    sid       = "CloudTrailWrite"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.logs.arn}/cloudtrail/AWSLogs/${local.account_id}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }

  statement {
    sid       = "LoadBalancerWrite"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.logs.arn}/alb/AWSLogs/${local.account_id}/*"]

    principals {
      type        = "AWS"
      identifiers = [data.aws_elb_service_account.current.arn]
    }
  }

  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.logs.arn,
      "${aws_s3_bucket.logs.arn}/*",
    ]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "logs" {
  bucket = aws_s3_bucket.logs.id
  policy = data.aws_iam_policy_document.logs_bucket.json

  depends_on = [aws_s3_bucket_public_access_block.logs]
}

# ---------------------------------------------------------------------------
# CloudTrail
# ---------------------------------------------------------------------------

# Encrypts the CloudTrail log files. Reading the trail then needs kms:Decrypt
# on this key as well as s3:GetObject on the bucket.
resource "aws_kms_key" "cloudtrail" {
  description         = "Encrypts the litepress CloudTrail log files"
  enable_key_rotation = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AccountAdministers"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${local.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "CloudTrailEncrypts"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "kms:GenerateDataKey*"
        Resource  = "*"
        Condition = {
          StringEquals = { "aws:SourceArn" = local.trail_arn }
          StringLike   = { "kms:EncryptionContext:aws:cloudtrail:arn" = "arn:aws:cloudtrail:*:${local.account_id}:trail/*" }
        }
      },
      {
        Sid       = "CloudTrailDescribes"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "kms:DescribeKey"
        Resource  = "*"
      }
    ]
  })
}

# Records every AWS API call in all regions, including IAM and other global
# services. Log file validation lets us prove later that no log was changed.
resource "aws_cloudtrail" "main" {
  name                          = local.trail_name
  s3_bucket_name                = aws_s3_bucket.logs.id
  s3_key_prefix                 = "cloudtrail"
  is_multi_region_trail         = true
  include_global_service_events = true
  enable_log_file_validation    = true
  kms_key_id                    = aws_kms_key.cloudtrail.arn

  depends_on = [aws_s3_bucket_policy.logs]
}
