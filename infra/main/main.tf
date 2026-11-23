# Litepress infrastructure: settings for the state, its encryption, and AWS.

variable "region" {
  description = "AWS region for all Litepress resources."
  type        = string
  default     = "eu-central-1"
}

locals {
  state_bucket  = "litepress-tofu-state-59376934"
  state_kms_key = "alias/litepress-tofu-state"
}

terraform {
  required_version = "~> 1.13.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    # random and tls generate the app's secrets (see secrets.tf).
    random = {
      source  = "hashicorp/random"
      version = "~> 3.9"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.1"
    }
  }

  # OpenTofu stores the state in the bucket created by infra/bootstrap.
  # use_lockfile stops two people from running apply at the same time.
  backend "s3" {
    bucket       = local.state_bucket
    key          = "main/terraform.tfstate"
    region       = var.region
    use_lockfile = true
  }

  # OpenTofu encrypts the state and saved plans with the KMS key before
  # writing them anywhere. enforced = true refuses to write them unencrypted.
  encryption {
    key_provider "aws_kms" "state" {
      kms_key_id = local.state_kms_key
      region     = var.region
      key_spec   = "AES_256"
    }

    method "aes_gcm" "state" {
      keys = key_provider.aws_kms.state
    }

    state {
      method   = method.aes_gcm.state
      enforced = true
    }

    plan {
      method   = method.aes_gcm.state
      enforced = true
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "litepress"
      Component = "main"
      ManagedBy = "opentofu"
    }
  }
}
