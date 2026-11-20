# Amazon Cognito: the user pool where people sign up and log in, and the
# app client that Litepress uses for OpenID Connect login.

locals {
  app_urls = ["http://localhost:3000", "https://${local.app_domain}"]
}

# The user pool: the directory of user accounts.
resource "aws_cognito_user_pool" "main" {
  name                     = "litepress"
  username_attributes      = ["email"]
  auto_verified_attributes = ["email"]

  # Sign-up asks for a display name. The app shows it as the author of posts
  # and comments, so the email address is never shown publicly. Cognito
  # cannot add a required attribute to an existing pool: changing this block
  # replaces the pool, and with it all its users.
  schema {
    name                = "name"
    attribute_data_type = "String"
    required            = true
    mutable             = true

    string_attribute_constraints {
      min_length = 1
      max_length = 64
    }
  }

  password_policy {
    minimum_length                   = 12
    require_lowercase                = true
    require_uppercase                = true
    require_numbers                  = true
    require_symbols                  = false
    temporary_password_validity_days = 7
  }

  # Users may turn on MFA with an authenticator app.
  mfa_configuration = "OPTIONAL"
  software_token_mfa_configuration {
    enabled = true
  }

  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_email"
      priority = 1
    }
  }
}

# The app client: Litepress's identity toward the user pool.
resource "aws_cognito_user_pool_client" "app" {
  name         = "litepress-web"
  user_pool_id = aws_cognito_user_pool.main.id

  generate_secret                      = true
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_scopes                 = ["openid", "email", "profile"]
  supported_identity_providers         = ["COGNITO"]

  callback_urls = [for url in local.app_urls : "${url}/auth/callback"]
  logout_urls   = [for url in local.app_urls : "${url}/"]

  # Only the hosted login page may check passwords; the app never sees them.
  explicit_auth_flows           = ["ALLOW_REFRESH_TOKEN_AUTH"]
  prevent_user_existence_errors = "ENABLED"

  id_token_validity     = 60
  access_token_validity = 60
  token_validity_units {
    id_token     = "minutes"
    access_token = "minutes"
  }
}

# The hosted login page at Cognito's own address.
resource "aws_cognito_user_pool_domain" "main" {
  domain       = "litepress-bayram"
  user_pool_id = aws_cognito_user_pool.main.id
}

# The two addresses the app needs (passed to the container in ecs.tf).
locals {
  cognito_issuer       = "https://${aws_cognito_user_pool.main.endpoint}"
  cognito_login_domain = "https://${aws_cognito_user_pool_domain.main.domain}.auth.${var.region}.amazoncognito.com"
}

output "cognito_issuer" {
  description = "OpenID Connect issuer URL of the user pool."
  value       = local.cognito_issuer
}

output "cognito_client_id" {
  description = "Client id of the Litepress app client."
  value       = aws_cognito_user_pool_client.app.id
}

output "cognito_client_secret" {
  description = "Client secret of the Litepress app client."
  value       = aws_cognito_user_pool_client.app.client_secret
  sensitive   = true
}

output "cognito_login_domain" {
  description = "Base URL of the hosted login page."
  value       = local.cognito_login_domain
}
