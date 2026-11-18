class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  helper_method :current_user

  private

  # The logged-in user (oid, tid, name, email), or nil.
  def current_user
    @current_user ||= User.find_by(id: session[:user_id])
  end

  # For pages that need a login.
  def require_login
    redirect_to root_path unless current_user
  end

  # Checks <role, action, resource, scope> against the matrix in Authorization.
  # Denies with 403 (AUTHZ-6) rather than a redirect, so a denial is visibly
  # distinct from "page doesn't exist" or "please log in".
  def authorize!(action, resource, owner: false)
    role = current_user&.role&.to_sym || :anonymous
    return if Authorization.allowed?(role: role, action: action, resource: resource, owner: owner)

    log_authorization_failure(action, resource)
    head :forbidden
  end

  # TODO (Stage A step 7): write this denial to the AuditLog model once it
  # exists, with principal/action/resource/result, per AUTHZ-6.
  def log_authorization_failure(action, resource)
    Rails.logger.warn("authorization denied: role=#{current_user&.role || 'anonymous'} action=#{action} resource=#{resource}")
  end
end
