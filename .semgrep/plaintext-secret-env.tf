variable "k" {}

locals {
  container = {
    environment = [
      # ok: plaintext-secret-env
      { name = "RAILS_ENV", value = "production" },
      # ruleid: plaintext-secret-env
      { name = "SECRET_KEY_BASE", value = "420ff609e1c5" },
      # ruleid: plaintext-secret-env
      { name = "AWS_SECRET_ACCESS_KEY", value = var.k },
    ]
    secrets = [
      # ok: plaintext-secret-env
      { name = "DB_PASSWORD", valueFrom = "arn:aws:secretsmanager:eu-central-1:111122223333:secret:db" },
      # ok: plaintext-secret-env
      { name = "COGNITO_SECRET", valueFrom = var.k },
      # ruleid: plaintext-secret-env
      { name = "API_TOKEN", valueFrom = "420ff609e1c5" },
    ]
  }
}

resource "aws_codebuild_project" "app" {
  name         = "test"
  service_role = "arn:aws:iam::111122223333:role/test"
  artifacts { type = "NO_ARTIFACTS" }
  source { type = "NO_SOURCE" }

  environment {
    compute_type = "BUILD_GENERAL1_SMALL"
    image        = "aws/codebuild/standard:7.0"
    type         = "LINUX_CONTAINER"

    # ok: plaintext-secret-env
    environment_variable {
      name  = "IMAGE_TAG"
      value = "latest"
    }
    # ruleid: plaintext-secret-env
    environment_variable {
      name  = "DATABASE_PASSWORD"
      value = "420ff609e1c5"
    }
    # ok: plaintext-secret-env
    environment_variable {
      name  = "DATABASE_PASSWORD"
      value = "litepress/db"
      type  = "SECRETS_MANAGER"
    }
    # ok: plaintext-secret-env
    environment_variable {
      name  = "API_KEY"
      type  = "PARAMETER_STORE"
      value = "/litepress/api-key"
    }
  }
}
