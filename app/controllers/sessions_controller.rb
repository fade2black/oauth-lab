class SessionsController < ApplicationController
  # POST /login: start the login (step 5)
  def create
    # state: checked in the callback, to make sure this browser started this login
    state = SecureRandom.urlsafe_base64(32)
    # nonce: Entra copies it into the ID token. We check it later
    nonce = SecureRandom.urlsafe_base64(32)
    # code_verifier: stays on our server; only its hash (code_challenge) goes to IdP
    code_verifier = SecureRandom.urlsafe_base64(64) # 86 characters (PKCE allows 43-128)

    # Stored on the server. The browser only holds the session ID cookie.
    # `allow_other_host: true` is needed because Rails blocks redirects to other domains by default.
    session[:oauth] = { "state" => state, "nonce" => nonce, "code_verifier" => code_verifier }

    redirect_to authorization_url(state:, nonce:, code_verifier:), allow_other_host: true
  end

  # GET /auth/callback: Entra sends the browser back here (steps 6-8)
  def callback
    head :not_implemented
  end

  # DELETE /logout (step 9)
  def destroy
    head :not_implemented
  end

  private

  def authorization_url(state:, nonce:, code_verifier:)
    query = {
      client_id: Rails.application.credentials.dig(:entra, :client_id),
      response_type: "code", # authorization code flow
      redirect_uri: Rails.configuration.x.entra.redirect_uri,
      response_mode: "query", # code and state come back in the URL query
      scope: "openid profile email", # openid = OIDC login, profile = name, email = for display only
      state:,
      nonce:,
      code_challenge: code_challenge_for(code_verifier),
      code_challenge_method: "S256"
    }

    "#{Entra::Discovery.config.fetch("authorization_endpoint")}?#{query.to_query}"
  end

  # PKCE: BASE64URL(SHA256(code_verifier)), without "=" padding
  def code_challenge_for(code_verifier)
    Base64.urlsafe_encode64(Digest::SHA256.digest(code_verifier), padding: false)
  end
end
