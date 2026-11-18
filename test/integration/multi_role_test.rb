require "test_helper"

class MultiRoleTest < ActionDispatch::IntegrationTest
  include FakeEntra

  def published_post
    author = User.create!(oid: "author-1", tid: tenant_id, roles: [ "author" ])
    Post.create!(title: "A post", body: "body", author: author, status: "published")
  end

  test "an admin who also holds moderator can delete any comment" do
    post_record = published_post
    bob = User.create!(oid: "bob", tid: tenant_id, roles: [ "reader" ])
    comment = post_record.comments.create!(body: "spam", user: bob)
    User.create!(oid: "zara", tid: tenant_id, roles: [ "admin", "moderator" ])

    log_in_as("zara")
    delete comment_path(comment)

    assert_redirected_to post_record
    assert_not Comment.exists?(comment.id)
  end

  test "a reader who is also an author can both comment and write posts" do
    post_record = published_post
    User.create!(oid: "carol", tid: tenant_id, roles: [ "reader", "author" ])
    log_in_as("carol")

    post post_comments_path(post_record), params: { comment: { body: "Nice!" } }
    assert_redirected_to post_record

    post posts_path, params: { post: { title: "Carol's draft", body: "hi" } }
    assert_response :redirect
    assert Post.exists?(title: "Carol's draft")
  end

  test "controls are shown only to roles that may use them" do
    post_record = published_post
    User.create!(oid: "zara", tid: tenant_id, roles: [ "admin" ])
    log_in_as("zara")

    get post_path(post_record)
    assert_select "textarea[name='comment[body]']", count: 0

    get posts_path
    assert_select "a[href='#{new_post_path}']", count: 0
    assert_select "a[href='#{admin_users_path}']"
  end

  test "a denial renders a readable page with a 403 status" do
    User.create!(oid: "zara", tid: tenant_id, roles: [ "admin" ])
    log_in_as("zara")

    get new_post_path

    assert_response :forbidden
    assert_match "You don't have permission to do that.", response.body
    assert_match "Your roles:", response.body
  end
end
