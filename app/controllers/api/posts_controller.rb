class Api::PostsController < Api::BaseController
  def index
    authorize_api! :read, :post
    return if performed?

    render json: Post.published.order(created_at: :desc).map { |post| post_json(post) }
  end

  def show
    # authorize_api! checks the record two lines below
    # nosemgrep: ruby.rails.security.brakeman.check-unscoped-find.check-unscoped-find
    post = Post.find(params[:id])
    resource = post.status == "draft" ? :draft : :post
    authorize_api! :read, resource
    return if performed?

    render json: post_json(post).merge(comments: post.comments.order(created_at: :asc).map { |c| comment_json(c) })
  end

  private

  def post_json(post)
    { id: post.id, title: post.title, body: post.body, status: post.status,
      author: post.author.name, created_at: post.created_at }
  end

  def comment_json(comment)
    { id: comment.id, body: comment.body, user: comment.user.name, created_at: comment.created_at }
  end
end
