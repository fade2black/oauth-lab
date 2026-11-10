module Entra
  # Validates the ID token from Entra's /token response (OIDC Core, section 3.1.3.7).
  class IdToken
    class Invalid < StandardError; end

      class << self
        # Returns the token's claims if every check passes, raises Invalid otherwise.
        def validate!(id_token, nonce:)
          raise Invalid, "no id_token in token response" if id_token.blank?
          raise Invalid, "no nonce in session" if nonce.blank?

          claims, _header = JWT.decode(
            id_token,
            nil, # no fixed key: jwks_loader supplies Entra's public keys
            true, # verify signature and claims
            algorithms: [ "RS256" ], # the only algorithm accepted
            jwks: jwks_loader, # signature checked with Entra's public keys
            iss: Discovery.expected_issuer, # issued by our tenant's Entra
            verify_iss: true,
            aud: client_id, # issued for our app
            verify_aud: true,
            required_claims: %w[exp iat nonce oid tid], # must be present; exp and nbf are checked automatically
            leeway: 30 # seconds of clock difference tolerated
          )

          # nonce: ties this ID token to the login started in this browser.
          raise Invalid, "nonce mismatch" unless ActiveSupport::SecurityUtils.secure_compare(claims["nonce"], nonce)

          # tid: the user must belong to our tenant.
          raise Invalid, "wrong tenant" unless claims["tid"] == tenant_id

          claims
        rescue JWT::DecodeError => e
          raise Invalid, e.message
        end

        private

        def jwks_loader
          lambda do |options|
            # An unknown key ID means Entra has rotated its keys: fetch them again.
            Rails.cache.delete("entra:jwks") if options[:kid_not_found]
            JWT::JWK::Set.new(Discovery.jwks)
          end
        end

        def client_id
          Rails.application.credentials.dig(:entra, :client_id)
        end

        def tenant_id
          Rails.application.credentials.dig(:entra, :tenant_id)
        end
      end
  end
end
