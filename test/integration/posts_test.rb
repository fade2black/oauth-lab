require "test_helper"

class PostsTest < ActionDispatch::IntegrationTest
  include FakeEntra

  test "the posts index is visible without logging in" do
    get posts_path
    assert_response :success
  end

  test "creating a post requires a login" do
    get new_post_path
    assert_redirected_to root_path
  end

  test "a draft is visible to its author but not to another user" do
    author = User.create!(oid: "bob", tid: tenant_id, role: "reader")
    draft = Post.create!(title: "Bob's draft", body: "secret", author: author, status: "draft")

    log_in_as("alice")
    get post_path(draft)
    assert_redirected_to posts_path

    get posts_path
    assert_no_match "Bob&#39;s draft", response.body
  end

  test "an author sees their own draft" do
    log_in_as("bob")
    author = User.find_by(oid: "bob", tid: tenant_id)
    draft = Post.create!(title: "My draft", body: "secret", author: author, status: "draft")

    get post_path(draft)
    assert_response :success
    assert_match "My draft", response.body
  end

  test "a published post is visible to everyone" do
    author = User.create!(oid: "bob", tid: tenant_id, role: "reader")
    published = Post.create!(title: "Public post", body: "hello", author: author, status: "published")

    get post_path(published)
    assert_response :success
  end

  test "a user cannot edit another user's post (IDOR)" do
    author = User.create!(oid: "bob", tid: tenant_id, role: "reader")
    bobs_post = Post.create!(title: "Bob's post", body: "hello", author: author, status: "draft")

    log_in_as("alice")
    patch post_path(bobs_post), params: { post: { title: "Hacked" } }
    assert_redirected_to posts_path
    assert_equal "Bob's post", bobs_post.reload.title
  end

  test "a user cannot delete another user's post (IDOR)" do
    author = User.create!(oid: "bob", tid: tenant_id, role: "reader")
    bobs_post = Post.create!(title: "Bob's post", body: "hello", author: author, status: "draft")

    log_in_as("alice")
    delete post_path(bobs_post)
    assert_redirected_to posts_path
    assert Post.exists?(bobs_post.id)
  end

  test "a user cannot publish another user's post" do
    author = User.create!(oid: "bob", tid: tenant_id, role: "reader")
    bobs_post = Post.create!(title: "Bob's post", body: "hello", author: author, status: "draft")

    log_in_as("alice")
    patch publish_post_path(bobs_post)
    assert_redirected_to posts_path
    assert_equal "draft", bobs_post.reload.status
  end

  test "an author can publish their own draft" do
    log_in_as("bob")
    author = User.find_by(oid: "bob", tid: tenant_id)
    draft = Post.create!(title: "My draft", body: "secret", author: author, status: "draft")

    patch publish_post_path(draft)
    assert_redirected_to post_path(draft)
    assert_equal "published", draft.reload.status
  end

  test "author and status sent in the form are ignored (mass assignment)" do
    log_in_as("alice")
    other_author = User.create!(oid: "bob", tid: tenant_id, role: "reader")

    post posts_path, params: {
      post: { title: "hello", body: "world", status: "published", author_id: other_author.id }
    }

    created = Post.find_by!(title: "hello")
    alice = User.find_by(oid: "alice", tid: tenant_id)
    assert_equal alice, created.author
    assert_equal "draft", created.status
  end
end
