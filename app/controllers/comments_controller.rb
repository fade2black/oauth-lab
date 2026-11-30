class CommentsController < ApplicationController
  before_action :require_login
  before_action :set_post, only: %i[create]
  before_action :set_comment, only: %i[edit update destroy]

  def create
    # The commenter must be able to read the post first, so nobody can attach
    # a comment to another user's draft by guessing its id (AUTHZ-3).
    authorize! :read, post_resource_name, owner: @post.author == current_user
    return if performed?

    authorize! :create, :comment
    return if performed?

    # Drafts never take comments, not even from their author (AUTHZ-3).
    return head :unprocessable_content unless @post.status == "published"

    @comment = @post.comments.new(comment_params)
    @comment.user = current_user
    if @comment.save
      redirect_to @post
    else
      # the target is a Post record, so Rails builds our own path
      # nosemgrep: ruby.rails.security.audit.xss.avoid-redirect.avoid-redirect
      redirect_to @post, status: :see_other, alert: @comment.errors.full_messages.join(", ")
    end
  end

  def edit
    authorize! :write, :comment, owner: owns_comment?
  end

  def update
    authorize! :write, :comment, owner: owns_comment?
    return if performed?

    if @comment.update(comment_params)
      redirect_to @comment.post
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    authorize! :delete, :comment, owner: owns_comment?
    return if performed?

    post = @comment.post
    @comment.destroy
    redirect_to post, status: :see_other
  end

  private

  def set_post
    # create calls authorize! on the post
    # nosemgrep: ruby.rails.security.brakeman.check-unscoped-find.check-unscoped-find
    @post = Post.find(params[:post_id])
  end

  def set_comment
    # each action calls authorize! with the owner check
    # nosemgrep: ruby.rails.security.brakeman.check-unscoped-find.check-unscoped-find
    @comment = Comment.find(params[:id])
  end

  def post_resource_name
    @post.status == "draft" ? :draft : :post
  end

  def owns_comment?
    @comment.user == current_user
  end

  # Body only; user and post are never taken from the form.
  def comment_params
    params.expect(comment: [ :body ])
  end
end
