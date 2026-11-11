require "test_helper"

# Each test runs a full login in which the fake Entra returns a manipulated ID token.
# Every one of them must be rejected by Entra::IdToken (step 7).
class IdTokenTest < ActionDispatch::IntegrationTest
  include FakeEntra

  test "a valid ID token is accepted" do
    login_with_id_token { |nonce| id_token(nonce: nonce) }
    assert_redirected_to root_path
  end

  test "signature from another key is rejected" do
    other_key = OpenSSL::PKey::RSA.generate(2048)
    login_with_id_token { |nonce| id_token(nonce: nonce, key: other_key) }
    assert_rejected
  end

  test "unsigned token (alg: none) is rejected" do
    login_with_id_token do |nonce|
      claims = JWT.decode(id_token(nonce: nonce), nil, false).first # valid claims, read without checking
      header = Base64.urlsafe_encode64({ alg: "none", typ: "JWT" }.to_json, padding: false)
      payload = Base64.urlsafe_encode64(claims.to_json, padding: false)
      "#{header}.#{payload}." # no signature
    end
    assert_rejected
  end

  test "algorithm confusion (HS256 signed with Entra's public key) is rejected" do
    login_with_id_token do |nonce|
      id_token(nonce: nonce, key: KEY.public_key.to_pem, algorithm: "HS256")
    end
    assert_rejected
  end

  test "wrong issuer is rejected" do
    login_with_id_token do |nonce|
      id_token(nonce: nonce, iss: "https://login.microsoftonline.com/another-tenant/v2.0")
    end
    assert_rejected
  end

  test "wrong audience (token for another app) is rejected" do
    login_with_id_token { |nonce| id_token(nonce: nonce, aud: "another-app") }
    assert_rejected
  end

  test "expired token is rejected" do
    login_with_id_token do |nonce|
      id_token(nonce: nonce, iat: 3.hours.ago.to_i, nbf: 3.hours.ago.to_i, exp: 2.hours.ago.to_i)
    end
    assert_rejected
  end

  test "wrong nonce (token from another login) is rejected" do
    login_with_id_token { |_nonce| id_token(nonce: "nonce-of-another-login") }
    assert_rejected
  end

  test "missing nonce is rejected" do
    login_with_id_token { |_nonce| id_token(nonce: nil) }
    assert_rejected
  end

  test "wrong tenant (tid) is rejected" do
    login_with_id_token { |nonce| id_token(nonce: nonce, tid: "another-tenant") }
    assert_rejected
  end

  private

  # Starts a login, lets the fake Entra return the token built by the block, and opens the callback.
  def login_with_id_token
    params = start_login
    stub_entra_token(id_token: yield(params["nonce"]))
    get auth_callback_path, params: { code: "fake-code", state: params["state"] }
  end

  def assert_rejected
    assert_response :unauthorized
    assert_equal "Invalid ID token", response.body

    get root_path
    assert_no_match "Logged in as", response.body
  end
end
