class PostsController < ApplicationController
  before_action :require_login, except: %i[index show]
  before_action :set_post, only: %i[show edit update destroy publish]
  before_action :require_author, only: %i[edit update destroy publish]

  def index
    @posts = Post.published.order(created_at: :desc)
    @drafts = current_user ? current_user.posts.draft.order(created_at: :desc) : []
  end

  def show
    return if @post.status == "published" || @post.author == current_user

    redirect_to posts_path, status: :see_other # draft, not yours: treat as not found-ish
  end

  def new
    @post = Post.new
  end

  def create
    @post = current_user.posts.new(post_params)
    if @post.save
      redirect_to @post
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit; end

  def update
    if @post.update(post_params)
      redirect_to @post
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @post.destroy
    redirect_to posts_path, status: :see_other
  end

  def publish
    @post.update(status: "published")
    redirect_to @post
  end

  private

  def set_post
    @post = Post.find(params[:id])
  end

  def require_author
    redirect_to posts_path, status: :see_other unless @post.author == current_user
  end

  # Title and body only; author and status are never taken from the form.
  def post_params
    params.expect(post: [:title, :body])
  end
end