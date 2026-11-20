# Secrets: the app's secrets in AWS Secrets Manager. ECS reads them when it
# starts a container and passes them in as environment variables (see
# ecs.tf). The database password is not here: RDS generates and keeps it
# itself (see database.tf).
#
# OpenTofu generates the first two values with ephemeral resources, which
# exist only during a run, and hands them to Secrets Manager through
# write-only arguments (*_wo), which are sent to AWS but never stored. So
# the values never appear in the OpenTofu state. A later apply does not
# change them; to rotate one, increase its secret_string_wo_version.
#
# recovery_window_in_days = 0 deletes a secret at once on tofu destroy,
# instead of after a 7-30 day waiting period, so the next apply can reuse
# the name.

# 1. SECRET_KEY_BASE: Rails derives the keys that sign and encrypt cookies
# (and with them the session and CSRF tokens) from it.
ephemeral "random_password" "secret_key_base" {
  length  = 128
  special = false
}

resource "aws_secretsmanager_secret" "secret_key_base" {
  name                    = "litepress/secret-key-base"
  description             = "Rails secret_key_base for the Litepress app"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "secret_key_base" {
  secret_id                = aws_secretsmanager_secret.secret_key_base.id
  secret_string_wo         = ephemeral.random_password.secret_key_base.result
  secret_string_wo_version = 1
}

# 2. JWT_PRIVATE_KEY: the RSA key that signs the app's own API tokens
# (client-credentials grant). Rotating it invalidates the tokens already
# issued, which live for minutes only.
ephemeral "tls_private_key" "jwt" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "aws_secretsmanager_secret" "jwt_private_key" {
  name                    = "litepress/jwt-private-key"
  description             = "RSA key that signs the Litepress API tokens"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "jwt_private_key" {
  secret_id                = aws_secretsmanager_secret.jwt_private_key.id
  secret_string_wo         = ephemeral.tls_private_key.jwt.private_key_pem
  secret_string_wo_version = 1
}

# 3. COGNITO_CLIENT_SECRET: the Cognito app client's secret, for the app's
# token exchange. Cognito generates it and it changes every time the user
# pool is recreated, so OpenTofu copies it from the app client; the value is
# already in the state there.
resource "aws_secretsmanager_secret" "cognito_client_secret" {
  name                    = "litepress/cognito-client-secret"
  description             = "Cognito app client secret for the Litepress app"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "cognito_client_secret" {
  secret_id     = aws_secretsmanager_secret.cognito_client_secret.id
  secret_string = aws_cognito_user_pool_client.app.client_secret
}
