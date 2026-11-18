require "test_helper"

class AdminApiClientsTest < ActionDispatch::IntegrationTest
  include FakeEntra

  SECRET_PATTERN = /\b[0-9a-f]{64}\b/

  setup { User.create!(oid: "zara", tid: tenant_id, roles: [ "admin" ]) }

  test "an admin creates a client and sees its secret exactly once" do
    log_in_as("zara")
    get new_admin_api_client_path
    assert_response :success

    post admin_api_clients_path, params: { api_client: { role: "reader" } }

    assert_response :success
    assert_match "no-store", response.headers["Cache-Control"]
    client = ApiClient.order(:id).last
    secret = response.body[SECRET_PATTERN]
    assert ApiClient.authenticate(client_id: client.client_id, client_secret: secret)

    get admin_api_clients_path
    assert_match client.client_id, response.body
    assert_no_match secret, response.body
  end

  test "rotating a client's secret invalidates the old one" do
    client, old_secret = ApiClient.issue!(role: "reader")
    log_in_as("zara")

    patch rotate_admin_api_client_path(client)

    assert_response :success
    new_secret = response.body[SECRET_PATTERN]
    assert_nil ApiClient.authenticate(client_id: client.client_id, client_secret: old_secret)
    assert ApiClient.authenticate(client_id: client.client_id, client_secret: new_secret)
  end

  test "revoking a client cuts it off" do
    client, secret = ApiClient.issue!(role: "reader")
    log_in_as("zara")

    patch revoke_admin_api_client_path(client)

    assert_redirected_to admin_api_clients_path
    assert_nil ApiClient.authenticate(client_id: client.client_id, client_secret: secret)
  end

  test "every non-admin role is denied client management (AUTHZ-5)" do
    client, _secret = ApiClient.issue!(role: "reader")

    %w[reader author editor moderator].each do |role|
      User.create!(oid: "user-#{role}", tid: tenant_id, roles: [ role ])
      log_in_as("user-#{role}")

      get admin_api_clients_path
      assert_response :forbidden, "#{role} should be denied the list"
      post admin_api_clients_path, params: { api_client: { role: "admin" } }
      assert_response :forbidden, "#{role} should be denied create"
      patch revoke_admin_api_client_path(client)
      assert_response :forbidden, "#{role} should be denied revoke"
    end

    assert client.reload.active
    assert_equal 1, ApiClient.count
  end
end
