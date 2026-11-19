require "test_helper"

class LoginTest < ActionDispatch::IntegrationTest
  include FakeEntra

  test "a full login logs the user in" do
    params = start_login

    # Our app sent the browser to Entra with everything a secure login needs.
    assert_equal "code", params["response_type"]
    assert_equal "S256", params["code_challenge_method"]
    assert params["state"].present?
    assert params["nonce"].present?
    assert params["code_challenge"].present?

    # The fake Entra will return a valid ID token for this login's nonce.
    stub_entra_token(id_token: id_token(nonce: params["nonce"]))

    # The browser comes back to our callback with a code and the right state.
    get auth_callback_path, params: { code: "fake-code", state: params["state"] }
    assert_redirected_to root_path

    follow_redirect!
    assert_match "Logged in as", response.body
    assert_match "Test User", response.body
  end

  test "CSRF: a callback with a state from another browser is rejected" do
    # The Attacker starts a login in the Attacker's own browser.
    attacker_browser = open_session
    attacker = start_login(attacker_browser)
    stub_entra_token(id_token: id_token(nonce: attacker["nonce"], oid: "attacker"))

    # The Victim's browser (this test's own session) has started its own login.
    start_login

    # The Attacker makes the Victim's browser open the callback with the Attacker's state.
    get auth_callback_path, params: { code: "attacker-code", state: attacker["state"] }

    assert_response :unauthorized
    assert_equal "Invalid state", response.body
    assert_not_requested :post, "#{entra_base}/oauth2/v2.0/token" # the code was never exchanged

    get root_path
    assert_no_match "Logged in as", response.body # the Victim is not logged in
  end
  test "a login older than 10 minutes is rejected (AUTHN-2)" do
    params = start_login
    stub_entra_token(id_token: id_token(nonce: params["nonce"]))

    travel 11.minutes do
      get auth_callback_path, params: { code: "fake-code", state: params["state"] }
    end

    assert_response :unauthorized
    assert_equal "Login expired, please try again", response.body
    assert_not_requested :post, token_url # the code was never exchanged
  end

  test "replay: the same callback works only once" do
    params = start_login
    stub_entra_token(id_token: id_token(nonce: params["nonce"]))

    get auth_callback_path, params: { code: "fake-code", state: params["state"] }
    assert_redirected_to root_path

    # Same callback again: the session values were used up by the first one.
    get auth_callback_path, params: { code: "fake-code", state: params["state"] }
    assert_response :unauthorized
    assert_equal "Invalid state", response.body
    assert_requested :post, token_url, times: 1 # the code was exchanged only once
  end

  test "PKCE: /token receives the code_verifier that matches the code_challenge" do
    params = start_login
    assert_nil params["code_verifier"] # the verifier itself never goes to Entra via the browser

    stub_entra_token(id_token: id_token(nonce: params["nonce"]))
    get auth_callback_path, params: { code: "fake-code", state: params["state"] }

    assert_requested(:post, token_url) do |request|
      form = URI.decode_www_form(request.body).to_h
      verifier = form["code_verifier"].to_s
      challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)

      verifier.present? &&
        challenge == params["code_challenge"] &&
        form["grant_type"] == "authorization_code" &&
        form["code"] == "fake-code" &&
        form["redirect_uri"] == params["redirect_uri"]
    end
  end

  test "session fixation: the session ID changes at login" do
    params = start_login
    before_login = cookies["_oauth_lab_session"]
    assert before_login.present?

    stub_entra_token(id_token: id_token(nonce: params["nonce"]))
    get auth_callback_path, params: { code: "fake-code", state: params["state"] }

    after_login = cookies["_oauth_lab_session"]
    assert after_login.present?
    assert_not_equal before_login, after_login
  end
end
