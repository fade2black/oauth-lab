require "test_helper"

class PostsTest < ActionDispatch::IntegrationTest
  include FakeEntra

  def log_in_as_role(oid, role)
    log_in_as(oid)
    User.find_by(oid: oid, tid: tenant_id).update!(roles: [ role ])
  end

  test "the posts index is visible without logging in" do
    get posts_path
    assert_response :success
  end

  test "creating a post requires a login" do
    get new_post_path
    assert_redirected_to root_path
  end

  test "creating a post requires the author role" do
    User.create!(oid: "alice", tid: tenant_id, roles: [ "reader" ]) # an admin removed author
    log_in_as("alice")

    get new_post_path
    assert_response :forbidden

    post posts_path, params: { post: { title: "hello", body: "world" } }
    assert_response :forbidden
    assert_not Post.exists?(title: "hello")
  end

  test "a newly logged-in user can write and publish a post" do
    log_in_as("alice") # first login: reader + author

    post posts_path, params: { post: { title: "hello", body: "world" } }
    created = Post.find_by!(title: "hello")
    patch publish_post_path(created)

    assert_equal "published", created.reload.status
  end

  test "a draft is visible to its author but not to another user" do
    author = User.create!(oid: "bob", tid: tenant_id, roles: [ "author" ])
    draft = Post.create!(title: "Bob's draft", body: "secret", author: author, status: "draft")

    log_in_as("alice")
    get post_path(draft)
    assert_response :forbidden

    get posts_path
    assert_no_match "Bob&#39;s draft", response.body
  end

  test "an author sees their own draft" do
    log_in_as_role("bob", "author")
    author = User.find_by(oid: "bob", tid: tenant_id)
    draft = Post.create!(title: "My draft", body: "secret", author: author, status: "draft")

    get post_path(draft)
    assert_response :success
    assert_match "My draft", response.body
  end

  test "a published post is visible to everyone" do
    author = User.create!(oid: "bob", tid: tenant_id, roles: [ "author" ])
    published = Post.create!(title: "Public post", body: "hello", author: author, status: "published")

    get post_path(published)
    assert_response :success
  end

  test "a user cannot edit another user's post (IDOR)" do
    author = User.create!(oid: "bob", tid: tenant_id, roles: [ "author" ])
    bobs_post = Post.create!(title: "Bob's post", body: "hello", author: author, status: "draft")

    log_in_as_role("alice", "author")
    patch post_path(bobs_post), params: { post: { title: "Hacked" } }
    assert_response :forbidden
    assert_equal "Bob's post", bobs_post.reload.title
  end

  test "a user cannot delete another user's post (IDOR)" do
    author = User.create!(oid: "bob", tid: tenant_id, roles: [ "author" ])
    bobs_post = Post.create!(title: "Bob's post", body: "hello", author: author, status: "draft")

    log_in_as_role("alice", "author")
    delete post_path(bobs_post)
    assert_response :forbidden
    assert Post.exists?(bobs_post.id)
  end

  test "a user cannot publish another user's post" do
    author = User.create!(oid: "bob", tid: tenant_id, roles: [ "author" ])
    bobs_post = Post.create!(title: "Bob's post", body: "hello", author: author, status: "draft")

    log_in_as_role("alice", "author")
    patch publish_post_path(bobs_post)
    assert_response :forbidden
    assert_equal "draft", bobs_post.reload.status
  end

  test "an author can publish their own draft" do
    log_in_as_role("bob", "author")
    author = User.find_by(oid: "bob", tid: tenant_id)
    draft = Post.create!(title: "My draft", body: "secret", author: author, status: "draft")

    patch publish_post_path(draft)
    assert_redirected_to post_path(draft)
    assert_equal "published", draft.reload.status
  end

  test "an editor can write any published post" do
    author = User.create!(oid: "bob", tid: tenant_id, roles: [ "author" ])
    published = Post.create!(title: "Original", body: "hello", author: author, status: "published")

    log_in_as_role("eve", "editor")
    patch post_path(published), params: { post: { title: "Edited by editor" } }

    assert_redirected_to post_path(published)
    assert_equal "Edited by editor", published.reload.title
  end

  test "an editor cannot write a draft (AUTHZ-3)" do
    author = User.create!(oid: "bob", tid: tenant_id, roles: [ "author" ])
    draft = Post.create!(title: "Bob's draft", body: "secret", author: author, status: "draft")

    log_in_as_role("eve", "editor")
    patch post_path(draft), params: { post: { title: "Edited by editor" } }

    assert_response :forbidden
    assert_equal "Bob's draft", draft.reload.title
  end

  test "an editor cannot publish or delete a post (AUTHZ-4)" do
    author = User.create!(oid: "bob", tid: tenant_id, roles: [ "author" ])
    published = Post.create!(title: "Original", body: "hello", author: author, status: "published")

    log_in_as_role("eve", "editor")

    patch publish_post_path(published)
    assert_response :forbidden

    delete post_path(published)
    assert_response :forbidden
    assert Post.exists?(published.id)
  end

  test "an admin has no content rights over posts (AUTHZ-5)" do
    author = User.create!(oid: "bob", tid: tenant_id, roles: [ "author" ])
    published = Post.create!(title: "Original", body: "hello", author: author, status: "published")

    log_in_as_role("zara", "admin")

    post posts_path, params: { post: { title: "hello", body: "world" } }
    assert_response :forbidden

    patch post_path(published), params: { post: { title: "Edited by admin" } }
    assert_response :forbidden
    assert_equal "Original", published.reload.title
  end

  test "author and status sent in the form are ignored (mass assignment)" do
    log_in_as_role("alice", "author")
    other_author = User.create!(oid: "bob", tid: tenant_id, roles: [ "author" ])

    post posts_path, params: {
      post: { title: "hello", body: "world", status: "published", author_id: other_author.id }
    }

    created = Post.find_by!(title: "hello")
    alice = User.find_by(oid: "alice", tid: tenant_id)
    assert_equal alice, created.author
    assert_equal "draft", created.status
  end
end
