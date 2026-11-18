class CommentsController < ApplicationController
  before_action :require_login
  before_action :set_post, only: %i[create]
  before_action :set_comment, only: %i[edit update destroy]
  before_action :require_reader, only: %i[create]
  before_action :require_own_comment, only: %i[edit update]
  before_action :require_own_comment_or_moderator, only: %i[destroy]

  def create
    @comment = @post.comments.new(comment_params)
    @comment.user = current_user
    if @comment.save
      redirect_to @post
    else
      redirect_to @post, status: :see_other, alert: @comment.errors.full_messages.join(", ")
    end
  end

  def edit; end

  def update
    if @comment.update(comment_params)
      redirect_to @comment.post
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    post = @comment.post
    @comment.destroy
    redirect_to post, status: :see_other
  end

  private

  def set_post
    @post = Post.find(params[:post_id])
  end

  def set_comment
    @comment = Comment.find(params[:id])
  end

  def require_reader
    redirect_to posts_path, status: :see_other unless current_user.role == "reader"
  end

  def require_own_comment
    return if current_user.role == "reader" && @comment.user == current_user

    redirect_to @comment.post, status: :see_other
  end

  def require_own_comment_or_moderator
    return if (current_user.role == "reader" && @comment.user == current_user) || current_user.role == "moderator"

    redirect_to @comment.post, status: :see_other
  end

  # Body only; user and post are never taken from the form.
  def comment_params
    params.expect(comment: [:body])
  end
end

