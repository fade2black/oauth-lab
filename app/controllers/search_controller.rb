# GET /search?q=... - open to anyone, published posts only (INPUT-1, INPUT-2).
class SearchController < ApplicationController
  MAX_LENGTH = 100

  def index
    authorize! :read, :post
    return if performed?

    # A crafted request can send q as an array or hash; treat that as empty.
    @query = params[:q].is_a?(String) ? params[:q].strip : ""

    if @query.length > MAX_LENGTH
      flash.now[:alert] = "Search text can be at most #{MAX_LENGTH} characters."
      render :index, status: :unprocessable_content
    elsif @query.present?
      @posts = Post.search(@query).includes(:author)
    end
  end
end
