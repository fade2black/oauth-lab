require "test_helper"

class OauthTokensTest < ActionDispatch::IntegrationTest
  setup { Rails.cache.clear } # fresh rate-limit counters per test

  test "a valid client receives a short-lived bearer token" do
    client, secret = ApiClient.issue!(role: "reader")

    post oauth_token_path, params: { client_id: client.client_id, client_secret: secret }

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal "Bearer", body["token_type"]
    assert_equal 900, body["expires_in"]
    assert_equal client.client_id, ApiToken::Verifier.verify(body["access_token"])
  end

  test "an unknown client is rejected" do
    post oauth_token_path, params: { client_id: "no-such-client", client_secret: "whatever" }
    assert_response :unauthorized
  end

  test "the wrong secret is rejected" do
    client, _secret = ApiClient.issue!(role: "reader")
    post oauth_token_path, params: { client_id: client.client_id, client_secret: "wrong" }
    assert_response :unauthorized
  end

  test "a missing or non-string secret is rejected like a wrong one" do
    client, _secret = ApiClient.issue!(role: "reader")

    post oauth_token_path, params: { client_id: client.client_id }
    assert_response :unauthorized # was 500: a client-id oracle (CWE-204)

    post oauth_token_path, params: { client_id: client.client_id, client_secret: [ "x" ] }
    assert_response :unauthorized
  end

  test "an inactive client is rejected" do
    client, secret = ApiClient.issue!(role: "reader")
    client.update!(active: false)

    post oauth_token_path, params: { client_id: client.client_id, client_secret: secret }
    assert_response :unauthorized
  end

  test "one source IP is limited even when it tries a different client id each time" do
    10.times do |i|
      post oauth_token_path, params: { client_id: "guess-#{i}", client_secret: "x" }
      assert_response :unauthorized
    end

    post oauth_token_path, params: { client_id: "guess-10", client_secret: "x" }
    assert_response :too_many_requests
  end

  test "one client id is limited even when requests come from different IPs" do
    client, secret = ApiClient.issue!(role: "reader")

    10.times do |i|
      post oauth_token_path, params: { client_id: client.client_id, client_secret: "wrong" },
                             env: { "REMOTE_ADDR" => "203.0.113.#{i + 1}" }
      assert_response :unauthorized
    end

    # Even the right secret is refused now, from yet another IP.
    post oauth_token_path, params: { client_id: client.client_id, client_secret: secret },
                           env: { "REMOTE_ADDR" => "203.0.113.99" }
    assert_response :too_many_requests
  end
end
