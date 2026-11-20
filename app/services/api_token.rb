# Shared identity for the app's own RS256-signed API tokens (client-credentials
# grant, AUTHN-8 through AUTHN-11) - entirely separate from Cognito's tokens.
module ApiToken
  ISSUER = "litepress"
  AUDIENCE = "litepress-api"
  LIFETIME = 15.minutes

  # In production ECS passes the key from Secrets Manager as JWT_PRIVATE_KEY;
  # in development it comes from the Rails credentials.
  def self.signing_key
    @signing_key ||= OpenSSL::PKey::RSA.new(
      ENV["JWT_PRIVATE_KEY"].presence || Rails.application.credentials.dig(:jwt, :private_key)
    )
  end
end
