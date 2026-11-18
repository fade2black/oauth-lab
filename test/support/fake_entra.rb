# Plays Entra ID in tests: discovery document, public keys and /token.
# Tests sign their own ID tokens with KEY; the fake key set publishes its public half.
module FakeEntra
  KEY = OpenSSL::PKey::RSA.generate(2048)
  KID = "test-key-1"

  def self.included(test_class)
    test_class.setup do
      Rails.cache.clear # fresh sessions and discovery cache for every test
      stub_entra_discovery
    end
  end

  def tenant_id
    Rails.application.credentials.dig(:entra, :tenant_id)
  end

  def client_id
    Rails.application.credentials.dig(:entra, :client_id)
  end

  def issuer
    "https://login.microsoftonline.com/#{tenant_id}/v2.0"
  end

  def entra_base
    "https://login.microsoftonline.com/#{tenant_id}"
  end

  # Fake discovery document and fake public key set.
  def stub_entra_discovery
    stub_request(:get, "#{issuer}/.well-known/openid-configuration").to_return_json(body: {
      issuer:                 issuer,
      authorization_endpoint: "#{entra_base}/oauth2/v2.0/authorize",
      token_endpoint:         "#{entra_base}/oauth2/v2.0/token",
      end_session_endpoint:   "#{entra_base}/oauth2/v2.0/logout",
      jwks_uri:               "#{entra_base}/discovery/v2.0/keys"
    })

    stub_request(:get, "#{entra_base}/discovery/v2.0/keys").to_return_json(body: {
      keys: [ JWT::JWK.new(KEY, kid: KID).export ] # public half only
    })
  end

  def token_url
    "#{entra_base}/oauth2/v2.0/token"
  end

  # Fake /token: returns the given ID token.
  def stub_entra_token(id_token:)
    stub_request(:post, token_url).to_return_json(body: {
      token_type:   "Bearer",
      access_token: "fake-access-token",
      id_token:     id_token
    })
  end

  # A signed ID token with valid claims. Override any claim, or pass nil to remove it.
  def id_token(nonce:, key: KEY, algorithm: "RS256", **overrides)
    now = Time.now.to_i
    claims = {
      iss: issuer, aud: client_id, tid: tenant_id,
      oid: "user-1", name: "Test User", email: "user1@example.com",
      nonce: nonce, iat: now, nbf: now, exp: now + 3600
    }.merge(overrides).compact

    JWT.encode(claims, key, algorithm, { kid: KID })
  end

  # Clicks "Log in" in the given browser (default: the test's own) and
  # returns the parameters our app sent to Entra (state, nonce, ...).
  def start_login(browser = self)
    browser.post login_path
    URI.decode_www_form(URI(browser.response.location).query).to_h
  end
  # A complete login as the user with this oid, in the given browser (default: the test's own).
  def log_in_as(oid, browser = self)
    params = start_login(browser)
    stub_entra_token(id_token: id_token(nonce: params["nonce"], oid: oid, name: oid))
    browser.get auth_callback_path, params: { code: "code-#{oid}", state: params["state"] }
  end
end
