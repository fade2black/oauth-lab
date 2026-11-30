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

    attributes = post_params
    @import_url = attributes.delete(:import_url).to_s.strip
    @post = current_user.posts.new(attributes)
    return if @import_url.present? && !import_body

    if @post.save
      # the target is a Post record, so Rails builds our own path
      # nosemgrep: ruby.rails.security.audit.xss.avoid-redirect.avoid-redirect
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

    if @post.update(post_params.except(:import_url)) # import is for new posts only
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
    # each action calls authorize! with the owner check
    # nosemgrep: ruby.rails.security.brakeman.check-unscoped-find.check-unscoped-find
    @post = Post.find(params[:id])
  end

  def resource_name
    @post.status == "draft" ? :draft : :post
  end

  def owns_post?
    @post.author == current_user
  end

  # Title and body only; author and status are never taken from the form.
  # import_url is used once by create and never stored (INPUT-3).
  def post_params
    params.expect(post: [ :title, :body, :import_url ])
  end

  # Replaces the body with the text at @import_url. On failure, shows the form
  # again with a generic error: the reason goes only to the log, so the
  # author never sees anything about the internal network (INPUT-4).
  def import_body
    @post.body = PostImporter.fetch(@import_url)
  rescue PostImporter::Error => e
    Rails.logger.warn("post import rejected: #{e.message}")
    @post.errors.add(:base, "This URL can't be imported. Use a public https:// link " \
                            "to a text or Markdown file of at most 100 KB.")
    render :new, status: :unprocessable_content
    false
  end
end
