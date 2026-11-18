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

  test "an inactive client is rejected" do
    client, secret = ApiClient.issue!(role: "reader")
    client.update!(active: false)

    post oauth_token_path, params: { client_id: client.client_id, client_secret: secret }
    assert_response :unauthorized
  end

  test "the token endpoint is rate-limited per client id and source IP" do
    client, secret = ApiClient.issue!(role: "reader")

    10.times do
      post oauth_token_path, params: { client_id: client.client_id, client_secret: secret }
      assert_response :success
    end

    post oauth_token_path, params: { client_id: client.client_id, client_secret: secret }
    assert_response :too_many_requests
  end
end
