class OauthTokensController < ActionController::API
  # Two independent limits (AUTHN-11): one per source IP, so one machine can't
  # guess secrets for many client ids, and one per client id, so many machines
  # can't guess one client's secret together.
  rate_limit to: 10, within: 1.minute, name: "token-by-ip",
             by: -> { request.remote_ip },
             with: -> { render json: { error: "rate_limited" }, status: :too_many_requests }
  rate_limit to: 10, within: 1.minute, name: "token-by-client",
             by: -> { params[:client_id].to_s },
             with: -> { render json: { error: "rate_limited" }, status: :too_many_requests }

  def create
    client = ApiClient.authenticate(client_id: params[:client_id], client_secret: params[:client_secret])
    return render json: { error: "invalid_client" }, status: :unauthorized unless client

    token = ApiToken::Issuer.issue(client_id: client.client_id)
    render json: { access_token: token, token_type: "Bearer", expires_in: ApiToken::LIFETIME.to_i }
  end
end
