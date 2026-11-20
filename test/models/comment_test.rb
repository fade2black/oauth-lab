require "test_helper"

class CommentTest < ActiveSupport::TestCase
  def valid_post
    author = User.create!(sub: "author-1", iss: "https://issuer.example", roles: [ "author" ])
    Post.create!(title: "t", body: "b", author: author, status: "published")
  end

  def valid_user
    User.create!(sub: "reader-1", iss: "https://issuer.example", roles: [ "reader" ])
  end

  test "body is required" do
    comment = Comment.new(post: valid_post, user: valid_user)
    assert_not comment.valid?
    assert_includes comment.errors[:body], "can't be blank"
  end

  test "a post is required" do
    comment = Comment.new(user: valid_user, body: "hi")
    assert_not comment.valid?
  end

  test "a user is required" do
    comment = Comment.new(post: valid_post, body: "hi")
    assert_not comment.valid?
  end
end
