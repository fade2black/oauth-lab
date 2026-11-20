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

# 3. The four Cognito settings, as one JSON secret: the issuer, client id,
# client secret and login domain. They change every time the user pool is
# recreated. Keeping them in one secret with a fixed ARN means the task
# definition never changes: ECS reads the current values whenever it starts
# a container, and the service in ecs.tf restarts the containers when they
# change. The client secret is already in the state through the app client.
resource "aws_secretsmanager_secret" "cognito" {
  name                    = "litepress/cognito"
  description             = "Cognito settings for the Litepress app"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "cognito" {
  secret_id = aws_secretsmanager_secret.cognito.id
  secret_string = jsonencode({
    issuer        = local.cognito_issuer
    client_id     = aws_cognito_user_pool_client.app.id
    client_secret = aws_cognito_user_pool_client.app.client_secret
    login_domain  = local.cognito_login_domain
  })
}
