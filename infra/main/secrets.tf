# Secrets: an entry in AWS Secrets Manager for the Rails master key, which
# decrypts config/credentials.yml.enc (and with it the Cognito client secret
# and the JWT signing key). OpenTofu creates only the empty entry; an
# administrator stores the value with the AWS CLI, so the key never appears
# in this code or in the OpenTofu state:
#
#   aws secretsmanager put-secret-value \
#     --secret-id litepress/rails-master-key \
#     --secret-string file://config/master.key
#
# ECS reads the value when it starts a container and passes it in as the
# RAILS_MASTER_KEY environment variable (see ecs.tf).

resource "aws_secretsmanager_secret" "rails_master_key" {
  name        = "litepress/rails-master-key"
  description = "Rails master key for the Litepress app"

  # Delete at once on tofu destroy instead of after a 7-30 day waiting
  # period, so the next apply can reuse the name.
  recovery_window_in_days = 0
}
