class PostsController < ApplicationController
  before_action :require_login, except: %i[index show]
  before_action :set_post, only: %i[show edit update destroy publish]

  def index
    @posts = Post.published.order(created_at: :desc)
    @drafts = current_user ? current_user.posts.draft.order(created_at: :desc) : []
  end

  def show
    authorize! :read, resource_name, owner: owns_post?
  end

  def new
    authorize! :create, :draft
    @post = Post.new
  end

  def create
    authorize! :create, :draft
    return if performed?

    @post = current_user.posts.new(post_params)
    if @post.save
      redirect_to @post
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
    authorize! :write, resource_name, owner: owns_post?
  end

  def update
    authorize! :write, resource_name, owner: owns_post?
    return if performed?

    if @post.update(post_params)
      redirect_to @post
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    authorize! :delete, resource_name, owner: owns_post?
    return if performed?

    @post.destroy
    redirect_to posts_path, status: :see_other
  end

  def publish
    authorize! :publish, :draft, owner: owns_post?
    return if performed?

    @post.update(status: "published")
    redirect_to @post
  end

  private

  def set_post
    @post = Post.find(params[:id])
  end

  def resource_name
    @post.status == "draft" ? :draft : :post
  end

  def owns_post?
    @post.author == current_user
  end

  # Title and body only; author and status are never taken from the form.
  def post_params
    params.expect(post: [ :title, :body ])
  end
end
