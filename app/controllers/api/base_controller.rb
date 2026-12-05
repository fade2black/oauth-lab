class Api::BaseController < ActionController::API
  before_action :authenticate_api_client!

  private

  def authenticate_api_client!
    client_id = ApiToken::Verifier.verify(bearer_token)
    @api_client = ApiClient.active.find_by(client_id: client_id)
    render json: { error: "invalid_token" }, status: :unauthorized unless @api_client
  rescue ApiToken::Verifier::Invalid
    render json: { error: "invalid_token" }, status: :unauthorized
  end

  def bearer_token
    request.headers["Authorization"]&.delete_prefix("Bearer ")
  end

  def authorize_api!(action, resource)
    return if Authorization.allowed?(role: @api_client.role.to_sym, action: action, resource: resource, owner: false)

    Rails.logger.warn("authorization denied: client=#{@api_client.client_id} role=#{@api_client.role} action=#{action} resource=#{resource}")
    render json: { error: "forbidden" }, status: :forbidden
  end
end
