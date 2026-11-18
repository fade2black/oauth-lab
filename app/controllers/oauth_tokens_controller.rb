class OauthTokensController < ActionController::API
  rate_limit to: 10, within: 1.minute,
             by: -> { "#{request.remote_ip}:#{params[:client_id]}" },
             with: -> { render json: { error: "rate_limited" }, status: :too_many_requests }

  def create
    client = ApiClient.authenticate(client_id: params[:client_id], client_secret: params[:client_secret])
    return render json: { error: "invalid_client" }, status: :unauthorized unless client

    token = ApiToken::Issuer.issue(client_id: client.client_id)
    render json: { access_token: token, token_type: "Bearer", expires_in: ApiToken::LIFETIME.to_i }
  end
end
