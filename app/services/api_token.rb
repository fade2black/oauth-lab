# Shared identity for the app's own RS256-signed API tokens (client-credentials
# grant, AUTHN-8 through AUTHN-11) - entirely separate from Entra's tokens.
module ApiToken
  ISSUER = "litepress"
  AUDIENCE = "litepress-api"
  LIFETIME = 15.minutes

  def self.signing_key
    @signing_key ||= OpenSSL::PKey::RSA.new(Rails.application.credentials.dig(:jwt, :private_key))
  end
end
