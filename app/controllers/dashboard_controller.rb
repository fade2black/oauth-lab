class DashboardController < ApplicationController
  before_action :require_login

  def show
    @claims = session[:id_token_claims]
  end
end
