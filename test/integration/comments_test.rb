require "test_helper"

class CommentsTest < ActionDispatch::IntegrationTest
  include FakeEntra

  def published_post
    author = User.create!(oid: "author-#{SecureRandom.hex(4)}", tid: tenant_id, roles: [ "author" ])
    Post.create!(title: "A post", body: "body", author: author, status: "published")
  end

  test "creating a comment requires a login" do
    post_record = published_post
    post post_comments_path(post_record), params: { comment: { body: "hi" } }
    assert_redirected_to root_path
  end

  test "a reader can comment on a post" do
    log_in_as("alice") # first login: reader + author
    post_record = published_post

    post post_comments_path(post_record), params: { comment: { body: "Nice post!" } }

    comment = Comment.find_by!(body: "Nice post!")
    assert_equal "alice", comment.user.oid
    assert_redirected_to post_record
  end

  test "nobody can comment on another user's draft (AUTHZ-3)" do
    author = User.create!(oid: "carol", tid: tenant_id, roles: [ "author" ])
    draft = Post.create!(title: "Secret draft", body: "body", author: author, status: "draft")
    log_in_as("alice") # reader + author, but not the draft's owner

    post post_comments_path(draft), params: { comment: { body: "found it" } }

    assert_response :forbidden
    assert_not Comment.exists?(body: "found it")
  end

  test "an author can comment on their own draft" do
    log_in_as("alice")
    alice = User.find_by!(oid: "alice", tid: tenant_id)
    draft = Post.create!(title: "My draft", body: "body", author: alice, status: "draft")

    post post_comments_path(draft), params: { comment: { body: "note to self" } }

    assert_redirected_to draft
    assert Comment.exists?(body: "note to self")
  end

  test "a non-reader role cannot comment" do
    User.create!(oid: "bob", tid: tenant_id, roles: [ "author" ]) # pre-existing role survives login
    log_in_as("bob")
    post_record = published_post

    post post_comments_path(post_record), params: { comment: { body: "Nice post!" } }

    assert_not Comment.exists?(body: "Nice post!")
    assert_response :forbidden
  end

  test "an admin has no comment rights (AUTHZ-5)" do
    User.create!(oid: "zara", tid: tenant_id, roles: [ "admin" ])
    bob = User.create!(oid: "bob", tid: tenant_id, roles: [ "reader" ])
    post_record = published_post
    bobs_comment = post_record.comments.create!(body: "bob's comment", user: bob)

    log_in_as("zara")

    post post_comments_path(post_record), params: { comment: { body: "Nice post!" } }
    assert_response :forbidden

    delete comment_path(bobs_comment)
    assert_response :forbidden
    assert Comment.exists?(bobs_comment.id)
  end

  test "a reader can edit their own comment" do
    log_in_as("alice")
    alice = User.find_by(oid: "alice", tid: tenant_id)
    post_record = published_post
    comment = post_record.comments.create!(body: "original", user: alice)

    patch comment_path(comment), params: { comment: { body: "edited" } }

    assert_redirected_to post_record
    assert_equal "edited", comment.reload.body
  end

  test "a reader cannot edit another reader's comment (IDOR)" do
    bob = User.create!(oid: "bob", tid: tenant_id, roles: [ "reader" ])
    post_record = published_post
    bobs_comment = post_record.comments.create!(body: "bob's comment", user: bob)

    log_in_as("alice")
    patch comment_path(bobs_comment), params: { comment: { body: "hacked" } }

    assert_response :forbidden
    assert_equal "bob's comment", bobs_comment.reload.body
  end

  test "a reader can delete their own comment" do
    log_in_as("alice")
    alice = User.find_by(oid: "alice", tid: tenant_id)
    post_record = published_post
    comment = post_record.comments.create!(body: "mine", user: alice)

    delete comment_path(comment)

    assert_redirected_to post_record
    assert_not Comment.exists?(comment.id)
  end

  test "a reader cannot delete another reader's comment (IDOR)" do
    bob = User.create!(oid: "bob", tid: tenant_id, roles: [ "reader" ])
    post_record = published_post
    bobs_comment = post_record.comments.create!(body: "bob's comment", user: bob)

    log_in_as("alice")
    delete comment_path(bobs_comment)

    assert_response :forbidden
    assert Comment.exists?(bobs_comment.id)
  end

  test "a moderator can delete any comment" do
    User.create!(oid: "mod", tid: tenant_id, roles: [ "moderator" ])
    bob = User.create!(oid: "bob", tid: tenant_id, roles: [ "reader" ])
    post_record = published_post
    bobs_comment = post_record.comments.create!(body: "bob's comment", user: bob)

    log_in_as("mod")
    delete comment_path(bobs_comment)

    assert_redirected_to post_record
    assert_not Comment.exists?(bobs_comment.id)
  end

  test "user and post sent in the form are ignored (mass assignment)" do
    log_in_as("alice")
    other_post = published_post
    post_record = published_post

    post post_comments_path(post_record), params: {
      comment: { body: "hello", user_id: 999, post_id: other_post.id }
    }

    comment = Comment.find_by!(body: "hello")
    alice = User.find_by(oid: "alice", tid: tenant_id)
    assert_equal alice, comment.user
    assert_equal post_record, comment.post
  end
end
