class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Pages for a logged-in user must not stay in the browser cache after logout (CWE-525).
  before_action { no_store if current_user }

  helper_method :current_user, :can?

  private

  # The logged-in user (sub, iss, name, email), or nil.
  def current_user
    @current_user ||= User.find_by(id: session[:user_id], active: true)
  end

  # For pages that need a login.
  def require_login
    redirect_to root_path unless current_user
  end

  # Checks <role, action, resource, scope> against the matrix in Authorization.
  # Denies with 403 (AUTHZ-6) rather than a redirect, so a denial is visibly
  # distinct from "page doesn't exist" or "please log in".
  def authorize!(action, resource, owner: false)
    return if can?(action, resource, owner: owner)

    log_authorization_failure(action, resource)
    render "shared/forbidden", status: :forbidden
  end

  # Same check as authorize!, without denying; views use it to hide controls.
  def can?(action, resource, owner: false)
    Authorization.allowed_any?(roles: current_roles, action: action, resource: resource, owner: owner)
  end

  def current_roles
    current_user ? current_user.roles : [ "anonymous" ]
  end

  def log_authorization_failure(action, resource)
    Rails.logger.warn("authorization denied: roles=#{current_roles.join(',')} action=#{action} resource=#{resource}")
  end
end
