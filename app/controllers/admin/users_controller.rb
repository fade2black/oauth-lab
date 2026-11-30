class Admin::UsersController < ApplicationController
  before_action :require_login
  before_action :set_user, only: %i[edit update]

  def index
    authorize! :read, :user
    return if performed?

    @users = User.order(:name)
  end

  def edit
    authorize! :write, :user
  end

  def update
    authorize! :write, :user
    return if performed?
    return redirect_to admin_users_path, alert: "You can't change your own roles or status." if @user == current_user

    if @user.update(user_params)
      redirect_to admin_users_path, notice: "User updated."
    else
      render :edit, status: :unprocessable_content
    end
  end

  private

  def set_user
    # admins manage any user, edit and update call authorize!
    # nosemgrep: ruby.rails.security.brakeman.check-unscoped-find.check-unscoped-find
    @user = User.find(params[:id])
  end

  def user_params
    params.expect(user: [ :active, roles: [] ])
  end
end
