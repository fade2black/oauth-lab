require "test_helper"

class PostTest < ActiveSupport::TestCase
  def valid_author
    User.create!(sub: "author-1", iss: "https://issuer.example", roles: [ "reader" ])
  end

  test "title and body are required" do
    post = Post.new(author: valid_author, status: "draft")
    assert_not post.valid?
    assert_includes post.errors[:title], "can't be blank"
    assert_includes post.errors[:body], "can't be blank"
  end

  test "status must be one of the fixed statuses" do
    post = Post.new(title: "t", body: "b", author: valid_author, status: "archived")
    assert_not post.valid?
    assert_includes post.errors[:status], "is not included in the list"
  end

  test "status defaults to draft" do
    post = Post.create!(title: "t", body: "b", author: valid_author)
    assert_equal "draft", post.status
  end

  test "published and draft scopes filter by status" do
    author = valid_author
    draft = Post.create!(title: "d", body: "b", author: author, status: "draft")
    published = Post.create!(title: "p", body: "b", author: author, status: "published")

    assert_equal [ draft ], Post.draft.to_a
    assert_equal [ published ], Post.published.to_a
  end
end
