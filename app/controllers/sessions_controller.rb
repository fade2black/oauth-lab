require "net/http"

class SessionsController < ApplicationController
  LOGIN_LIFETIME = 10.minutes

  # POST /login: start the login (step 5)
  def create
    # state: checked in the callback, to make sure this browser started this login
    state = SecureRandom.urlsafe_base64(32)
    # nonce: Cognito copies it into the ID token. We check it later
    nonce = SecureRandom.urlsafe_base64(32)
    # code_verifier: stays on our server; only its hash (code_challenge) goes to IdP
    code_verifier = SecureRandom.urlsafe_base64(64) # 86 characters (PKCE allows 43-128)

    # Stored on the server. The browser only holds the session ID cookie.
    # `allow_other_host: true` is needed because Rails blocks redirects to other domains by default.
    session[:oauth] = { "state" => state, "nonce" => nonce, "code_verifier" => code_verifier,
                        "started_at" => Time.now.to_i }

    redirect_to authorization_url(state:, nonce:, code_verifier:), allow_other_host: true
  end

  # GET /auth/callback: Cognito sends the browser back here
  def callback
    # Take the values out of THIS browser's session and remove them: one use only.
    oauth = session.delete(:oauth)

    # Cognito reported an error, e.g. the user clicked Cancel.
    if params[:error].present?
      return render plain: "Login failed: #{params[:error]}", status: :unauthorized
    end

    # CSRF defense: the state must match the one stored in this browser's session.
    unless oauth && params[:state].present? &&
           ActiveSupport::SecurityUtils.secure_compare(params[:state], oauth["state"])
      return render plain: "Invalid state", status: :unauthorized
    end

    # The login values are good for 10 minutes only (AUTHN-2).
    if Time.now.to_i - oauth["started_at"].to_i > LOGIN_LIFETIME.to_i
      return render plain: "Login expired, please try again", status: :unauthorized
    end

    tokens = exchange_code(params[:code], oauth["code_verifier"])
    return render plain: "Token exchange failed", status: :unauthorized unless tokens

    begin
      claims = Cognito::IdToken.validate!(tokens["id_token"], nonce: oauth["nonce"])
    rescue Cognito::IdToken::Invalid => e
      Rails.logger.warn("ID token rejected: #{e.message}")
      return render plain: "Invalid ID token", status: :unauthorized
    end

    # New session ID after login: defends against session fixation.
    reset_session

    # Identify the user by sub + iss (permanent), never by email.
    # `name` and `email` are for display only.
    user = User.find_or_create_by(sub: claims["sub"], iss: claims["iss"]) do |usr|
      usr.roles = [ "reader", "author" ]
    end

    return render plain: "Account disabled", status: :forbidden unless user.active

    user.update!(name: claims["name"], email: claims["email"])

    session[:user_id] = user.id
    session[:id_token_claims] = claims

    redirect_to root_path
  end

  # DELETE /logout
  def destroy
    reset_session # end our app's session

    # End Cognito's login session too, otherwise the next login would happen
    # silently. Cognito's discovery document lists no logout endpoint, so the
    # address is built here; logout_uri must be registered in the app client.
    query = { client_id: Cognito::Settings.client_id,
              logout_uri: Rails.configuration.x.cognito.logout_uri }
    redirect_to "#{Cognito::Settings.login_domain}/logout?#{query.to_query}",
                allow_other_host: true, status: :see_other
  end

  private

  def authorization_url(state:, nonce:, code_verifier:)
    query = {
      client_id: Cognito::Settings.client_id,
      response_type: "code", # authorization code flow
      redirect_uri: Rails.configuration.x.cognito.redirect_uri,
      scope: "openid profile email", # openid = OIDC login, profile = name, email = for display only
      state:,
      nonce:,
      code_challenge: code_challenge_for(code_verifier),
      code_challenge_method: "S256"
    }

    "#{Cognito::Discovery.config.fetch("authorization_endpoint")}?#{query.to_query}"
  end

  # PKCE: BASE64URL(SHA256(code_verifier)), without "=" padding
  def code_challenge_for(code_verifier)
    Base64.urlsafe_encode64(Digest::SHA256.digest(code_verifier), padding: false)
  end

  # Back channel: our server calls Cognito's /token directly.
  # Returns the parsed JSON response, or nil if Cognito refused.
  def exchange_code(code, code_verifier)
    uri = URI(Cognito::Discovery.config.fetch("token_endpoint"))

    form = {
      grant_type:    "authorization_code",
      code:,
      redirect_uri:  Rails.configuration.x.cognito.redirect_uri, # must equal the one sent in /login
      code_verifier:,                                         # PKCE proof
      client_id:     Cognito::Settings.client_id,
      client_secret: Cognito::Settings.client_secret                    # proves we are oauth-lab
    }

    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true,
                               open_timeout: 5, read_timeout: 5) do |http|
      http.post(uri.request_uri, URI.encode_www_form(form))
    end
    body = JSON.parse(response.body)

    unless response.is_a?(Net::HTTPSuccess)
      # Log only Cognito's error code, never the request (it contains the secret).
      Rails.logger.warn("Token exchange failed: #{body["error"]}")
      return nil
    end

    body
  end
end
