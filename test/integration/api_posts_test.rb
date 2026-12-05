require "test_helper"

class ApiPostsTest < ActionDispatch::IntegrationTest
  setup { Rails.cache.clear }

  def bearer_token_for(role: "reader")
    client, secret = ApiClient.issue!(role: role)
    post oauth_token_path, params: { client_id: client.client_id, client_secret: secret }
    JSON.parse(response.body)["access_token"]
  end

  def published_post
    author = User.create!(sub: "author-#{SecureRandom.hex(4)}", iss: "https://issuer.example", roles: [ "author" ])
    Post.create!(title: "A post", body: "body", author: author, status: "published")
  end

  test "listing posts requires a bearer token" do
    get api_posts_path
    assert_response :unauthorized
  end

  test "an invalid bearer token is rejected" do
    get api_posts_path, headers: { "Authorization" => "Bearer not-a-real-token" }
    assert_response :unauthorized
  end

  test "a valid token lists only published posts" do
    published = published_post
    draft = Post.create!(title: "Secret draft", body: "shh", author: published.author, status: "draft")

    token = bearer_token_for
    get api_posts_path, headers: { "Authorization" => "Bearer #{token}" }

    assert_response :success
    titles = JSON.parse(response.body).map { |p| p["title"] }
    assert_includes titles, published.title
    assert_not_includes titles, draft.title
  end

  test "a valid token reads a single published post with its comments" do
    post_record = published_post
    commenter = User.create!(sub: "commenter-#{SecureRandom.hex(4)}", iss: "https://issuer.example", roles: [ "reader" ])
    comment = post_record.comments.create!(body: "nice!", user: commenter)

    token = bearer_token_for
    get api_post_path(post_record), headers: { "Authorization" => "Bearer #{token}" }

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal post_record.title, body["title"]
    assert_equal 1, body["comments"].length
    assert_equal comment.body, body["comments"].first["body"]
  end

  test "a draft post is never reachable via the API, even with a valid token" do
    author = User.create!(sub: "bob-#{SecureRandom.hex(4)}", iss: "https://issuer.example", roles: [ "author" ])
    draft = Post.create!(title: "Secret draft", body: "shh", author: author, status: "draft")

    token = bearer_token_for
    get api_post_path(draft), headers: { "Authorization" => "Bearer #{token}" }

    assert_response :forbidden
  end

  test "a refused API request is logged with the client, role, action, and resource" do
    author = User.create!(sub: "bob-#{SecureRandom.hex(4)}", iss: "https://issuer.example", roles: [ "author" ])
    draft = Post.create!(title: "Secret draft", body: "shh", author: author, status: "draft")
    client, secret = ApiClient.issue!(role: "reader")
    post oauth_token_path, params: { client_id: client.client_id, client_secret: secret }
    token = JSON.parse(response.body)["access_token"]

    log = StringIO.new
    sink = ActiveSupport::Logger.new(log)
    Rails.logger.broadcast_to(sink)
    get api_post_path(draft), headers: { "Authorization" => "Bearer #{token}" }
    Rails.logger.stop_broadcasting_to(sink)

    assert_response :forbidden
    assert_includes log.string,
      "authorization denied: client=#{client.client_id} role=reader action=read resource=draft"
  end

  test "an expired token is rejected" do
    client, _secret = ApiClient.issue!(role: "reader")
    expired_token = JWT.encode(
      { iss: ApiToken::ISSUER, aud: ApiToken::AUDIENCE, sub: client.client_id,
        iat: 1.hour.ago.to_i, exp: 30.minutes.ago.to_i, jti: SecureRandom.uuid },
      ApiToken.signing_key, "RS256"
    )

    get api_posts_path, headers: { "Authorization" => "Bearer #{expired_token}" }
    assert_response :unauthorized
  end

  test "a token held by a client that is later revoked stops working" do
    client, secret = ApiClient.issue!(role: "reader")
    post oauth_token_path, params: { client_id: client.client_id, client_secret: secret }
    token = JSON.parse(response.body)["access_token"]

    client.revoke!

    get api_posts_path, headers: { "Authorization" => "Bearer #{token}" }
    assert_response :unauthorized
  end
end
