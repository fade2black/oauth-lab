module ApiToken
  class Issuer
    def self.issue(client_id:)
      now = Time.now.to_i
      payload = {
        iss: ISSUER,
        aud: AUDIENCE,
        sub: client_id,
        iat: now,
        exp: now + LIFETIME.to_i,
        jti: SecureRandom.uuid
      }
      JWT.encode(payload, ApiToken.signing_key, "RS256")
    end
  end
end
