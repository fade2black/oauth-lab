class SessionsController < ApplicationController
  # POST /login: start the login (step 5)
  def create
    head :not_implemented
  end

  # GET /auth/callback: Entra sends the browser back here (steps 6-8)
  def callback
    head :not_implemented
  end

  # DELETE /logout (step 9)
  def destroy
    head :not_implemented
  end
end
