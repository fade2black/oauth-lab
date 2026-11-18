require "test_helper"

class ApiClientTest < ActiveSupport::TestCase
  test "issue! returns a client and its plaintext secret, storing only the hash" do
    client, secret = ApiClient.issue!(role: "reader")

    assert client.persisted?
    assert_equal "reader", client.role
    assert client.active
    assert_not_equal secret, client.secret_digest
    assert_equal Digest::SHA256.hexdigest(secret), client.secret_digest
  end

  test "role must be one of the fixed roles" do
    client = ApiClient.new(client_id: "x", secret_digest: "y", secret_expires_at: 1.day.from_now, role: "superuser")
    assert_not client.valid?
    assert_includes client.errors[:role], "is not included in the list"
  end

  test "client_id is unique" do
    client, _secret = ApiClient.issue!(role: "reader")
    dup = ApiClient.new(client_id: client.client_id, secret_digest: "x", role: "reader", secret_expires_at: 1.day.from_now)
    assert_not dup.valid?
  end

  test "authenticate succeeds only with the correct secret" do
    client, secret = ApiClient.issue!(role: "reader")

    assert_equal client, ApiClient.authenticate(client_id: client.client_id, client_secret: secret)
    assert_nil ApiClient.authenticate(client_id: client.client_id, client_secret: "wrong")
    assert_nil ApiClient.authenticate(client_id: "no-such-client", client_secret: secret)
  end

  test "authenticate rejects an inactive client" do
    client, secret = ApiClient.issue!(role: "reader")
    client.update!(active: false)

    assert_nil ApiClient.authenticate(client_id: client.client_id, client_secret: secret)
  end

  test "authenticate rejects an expired secret" do
    client, secret = ApiClient.issue!(role: "reader")
    client.update!(secret_expires_at: 1.minute.ago)

    assert_nil ApiClient.authenticate(client_id: client.client_id, client_secret: secret)
  end
end
