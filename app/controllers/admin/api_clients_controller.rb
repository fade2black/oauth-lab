class Admin::ApiClientsController < ApplicationController
  before_action :require_login
  before_action :set_api_client, only: %i[rotate revoke]

  def index
    authorize! :read, :client
    return if performed?

    @api_clients = ApiClient.order(created_at: :desc)
  end

  def new
    authorize! :create, :client
  end

  def create
    authorize! :create, :client
    return if performed?

    @api_client, @secret = ApiClient.issue!(role: params.expect(api_client: [ :role ])[:role])
    render_secret
  rescue ActiveRecord::RecordInvalid
    redirect_to new_admin_api_client_path, alert: "Choose a valid role."
  end

  def rotate
    authorize! :write, :client
    return if performed?

    @secret = @api_client.rotate_secret!
    render_secret
  end

  def revoke
    authorize! :delete, :client
    return if performed?

    @api_client.revoke!
    redirect_to admin_api_clients_path, notice: "Client revoked."
  end

  private

  def set_api_client
    # admins manage any client; rotate and revoke call authorize!
    # nosemgrep: ruby.rails.security.brakeman.check-unscoped-find.check-unscoped-find
    @api_client = ApiClient.find(params[:id])
  end

  # The plaintext secret is rendered once in this response and never put in
  # the flash, the session, or a URL; no-store keeps the browser from caching it.
  def render_secret
    response.headers["Cache-Control"] = "no-store"
    render :secret
  end
end
