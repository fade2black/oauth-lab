# Bootstrap: creates the S3 bucket and KMS key that hold the OpenTofu state of
# all other Litepress infrastructure. Run once:
#
#   tofu init && tofu plan -out=bootstrap.tfplan && tofu apply bootstrap.tfplan
#
# This file's own state stays in a local terraform.tfstate (git-ignored). It
# holds no secrets, only the ids of the bucket and the key.

terraform {
  required_version = "~> 1.13.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

variable "region" {
  description = "AWS region for all Litepress resources."
  type        = string
  default     = "eu-central-1"
}

variable "state_bucket_name" {
  description = "Globally unique name of the S3 bucket that holds the OpenTofu state."
  type        = string
  default     = "litepress-tofu-state-59376934"
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "litepress"
      Component = "bootstrap"
      ManagedBy = "opentofu"
    }
  }
}

# KMS key that encrypts the state. AWS rotates it yearly.
resource "aws_kms_key" "state" {
  description             = "Encrypts the Litepress OpenTofu state"
  enable_key_rotation     = true
  deletion_window_in_days = 30
}

resource "aws_kms_alias" "state" {
  name          = "alias/litepress-tofu-state"
  target_key_id = aws_kms_key.state.key_id
}

# The S3 bucket that holds the state. OpenTofu refuses to delete it.
resource "aws_s3_bucket" "state" {
  bucket = var.state_bucket_name

  lifecycle {
    prevent_destroy = true
  }
}

# Only the bucket owner owns objects; ACLs are disabled.
resource "aws_s3_bucket_ownership_controls" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# No public access, ever.
resource "aws_s3_bucket_public_access_block" "state" {
  bucket = aws_s3_bucket.state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Every change keeps the previous version, so a broken state can be restored.
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

# S3 encrypts every object with our KMS key.
resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.state.arn
    }
    bucket_key_enabled = true
  }
}

# S3 deletes old state versions after 90 days.
resource "aws_s3_bucket_lifecycle_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    id     = "expire-old-state-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 90
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.state]
}

# Bucket policy: S3 refuses any request not made over TLS.
data "aws_iam_policy_document" "state_bucket" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.state.arn,
      "${aws_s3_bucket.state.arn}/*",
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

resource "aws_s3_bucket_policy" "state" {
  bucket = aws_s3_bucket.state.id
  policy = data.aws_iam_policy_document.state_bucket.json

  depends_on = [aws_s3_bucket_public_access_block.state]
}

output "state_bucket" {
  description = "S3 bucket for the OpenTofu state."
  value       = aws_s3_bucket.state.id
}

output "state_kms_key_alias" {
  description = "KMS key alias for the state bucket and state encryption."
  value       = aws_kms_alias.state.name
}
