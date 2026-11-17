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
end
