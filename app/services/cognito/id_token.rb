module Cognito
  # Validates the ID token from Cognito's /token response (OIDC Core, section 3.1.3.7)
  class IdToken
    class Invalid < StandardError; end

      class << self
        # Returns the token's claims if every check passes, raises Invalid otherwise.
        def validate!(id_token, nonce:)
          raise Invalid, "no id_token in token response" if id_token.blank?
          raise Invalid, "no nonce in session" if nonce.blank?

          claims, _header = JWT.decode(
            id_token, nil, true,
            algorithms: [ "RS256" ],
            jwks: jwks_loader,
            iss: Settings.issuer,      # issued by our user pool
            verify_iss: true,
            aud: Settings.client_id,   # issued for our app client
            verify_aud: true,
            required_claims: %w[exp iat nonce sub token_use],
            leeway: 30
          )

          raise Invalid, "nonce mismatch" unless ActiveSupport::SecurityUtils.secure_compare(claims["nonce"], nonce)

          # token_use: Cognito also issues access tokens signed with the same
          # keys; only an ID token may log a user in.
          # token_use is a public label ("id" or "access"), not a secret
          # nosemgrep: timing-unsafe-compare
          raise Invalid, "not an ID token" unless claims["token_use"] == "id"

          claims
        rescue JWT::DecodeError => e
          raise Invalid, e.message
        end

        private

        def jwks_loader
          lambda do |options|
            # An unknown key ID means Cognito has rotated its keys: fetch them again.
            Rails.cache.delete("cognito:jwks") if options[:kid_not_found]
            JWT::JWK::Set.new(Discovery.jwks)
          end
        end
      end
  end
end
