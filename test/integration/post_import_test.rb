require "test_helper"

# INPUT-3 and INPUT-4 through the new-post form (threat A3). The fetcher's
# own checks are tested in test/services/post_importer_test.rb.
class PostImportTest < ActionDispatch::IntegrationTest
  include FakeCognito

  URL = "https://93.184.216.34/post.md"

  test "an author imports a body from a URL into a new draft" do
    stub_request(:get, URL).to_return(body: "Imported text", headers: { "Content-Type" => "text/plain" })
    log_in_as("alice")

    post posts_path, params: { post: { title: "Imported", body: "", import_url: URL } }

    created = Post.find_by!(title: "Imported")
    assert_redirected_to post_path(created)
    assert_equal "Imported text", created.body
    assert_equal "draft", created.status
    assert_not_includes created.attributes.values.map(&:to_s), URL # the URL is not stored
  end

  test "a rejected URL creates no post and reveals nothing about the response" do
    log_in_as("alice")

    post posts_path, params: { post: { title: "Probe", body: "", import_url: "https://169.254.170.2/v4/task" } }

    assert_response :unprocessable_content
    assert_not Post.exists?(title: "Probe")
    assert_select ".form-errors", text: /can't be imported/
    assert_not_requested :any, /169\.254/
  end

  test "a user without the author role cannot trigger a fetch" do
    User.create!(sub: "alice", iss: issuer, roles: [ "reader" ])
    log_in_as("alice")

    post posts_path, params: { post: { title: "x", body: "", import_url: URL } }

    assert_response :forbidden
    assert_not_requested :get, URL
  end

  test "an anonymous visitor cannot trigger a fetch" do
    post posts_path, params: { post: { title: "x", body: "", import_url: URL } }

    assert_redirected_to root_path
    assert_not_requested :get, URL
  end

  test "editing a post ignores an import URL" do
    log_in_as("alice")
    post posts_path, params: { post: { title: "Mine", body: "original" } }
    mine = Post.find_by!(title: "Mine")

    patch post_path(mine), params: { post: { body: "edited", import_url: URL } }

    assert_equal "edited", mine.reload.body
    assert_not_requested :get, URL
  end
end
