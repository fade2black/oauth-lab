require "test_helper"

class UserProvisioningTest < ActionDispatch::IntegrationTest
  include FakeEntra

  test "a first login creates a reader-role user record" do
    log_in_as("alice")

    user = User.find_by(oid: "alice", tid: tenant_id)
    assert user
    assert_equal "reader", user.role
    assert_equal "alice", user.name # log_in_as sets name: oid
  end

  test "a second login for the same oid+tid reuses the record, refreshing name but not role" do
    log_in_as("alice")
    user = User.find_by(oid: "alice", tid: tenant_id)
    user.update!(role: "admin") # simulates an admin promotion between logins

    log_in_as("alice")

    assert_equal 1, User.where(oid: "alice", tid: tenant_id).count
    user.reload
    assert_equal "admin", user.role # role survives a re-login
    assert_equal "alice", user.name # display fields are still refreshed
  end
end
