# Plays Amazon Cognito in tests: discovery document, public keys and /token.
# Tests sign their own ID tokens with KEY; the fake key set publishes its public half.
module FakeCognito
  KEY = OpenSSL::PKey::RSA.generate(2048)
  KID = "test-key-1"

  def self.included(test_class)
    test_class.setup do
      Rails.cache.clear # fresh sessions and discovery cache for every test
      stub_cognito_discovery
    end
  end

  def issuer       = Cognito::Settings.issuer
  def client_id    = Cognito::Settings.client_id
  def login_domain = Cognito::Settings.login_domain
  def token_url    = "#{login_domain}/oauth2/token"

  # Fake discovery document and fake public key set, at Cognito's real paths.
  def stub_cognito_discovery
    stub_request(:get, "#{issuer}/.well-known/openid-configuration").to_return_json(body: {
      issuer:                 issuer,
      authorization_endpoint: "#{login_domain}/oauth2/authorize",
      token_endpoint:         token_url,
      jwks_uri:               "#{issuer}/.well-known/jwks.json"
    })

    stub_request(:get, "#{issuer}/.well-known/jwks.json").to_return_json(body: {
      keys: [ JWT::JWK.new(KEY, kid: KID).export ] # public half only
    })
  end

  # Fake /token: returns the given ID token.
  def stub_cognito_token(id_token:)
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
      iss: issuer, aud: client_id, token_use: "id",
      sub: "user-1", name: "Test User", email: "user1@example.com",
      nonce: nonce, iat: now, auth_time: now, exp: now + 3600
    }.merge(overrides).compact

    # jwt 3.3.2 refuses to sign HS256 with a public key, so I built the attack token by hand
    return ForgedToken.hs256(claims, key, { kid: KID }) if algorithm == "HS256"

    JWT.encode(claims, key, algorithm, { kid: KID })
  end

  # Clicks "Log in" in the given browser (default: the test's own) and
  # returns the parameters our app sent to Cognito (state, nonce, ...).
  def start_login(browser = self)
    browser.post login_path
    URI.decode_www_form(URI(browser.response.location).query).to_h
  end

  # A complete login as the user with this sub, in the given browser (default: the test's own).
  def log_in_as(sub, browser = self)
    params = start_login(browser)
    stub_cognito_token(id_token: id_token(nonce: params["nonce"], sub: sub, name: sub))
    browser.get auth_callback_path, params: { code: "code-#{sub}", state: params["state"] }
  end
end
