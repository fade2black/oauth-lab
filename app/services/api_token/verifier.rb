module ApiToken
  class Verifier
    class Invalid < StandardError; end

    # Returns the client_id (sub claim) if every check passes, raises Invalid otherwise.
    def self.verify(token)
      raise Invalid, "no token" if token.blank?

      claims, _header = JWT.decode(
        token,
        ApiToken.signing_key.public_key,
        true, # verify signature and claims
        algorithms: [ "RS256" ], # fixed algorithm: alg:none and HMAC are rejected
        iss: ISSUER,
        verify_iss: true,
        aud: AUDIENCE,
        verify_aud: true,
        required_claims: %w[sub exp iat jti]
      )
      claims["sub"]
    rescue JWT::DecodeError => e
      raise Invalid, e.message
    end
  end
end
