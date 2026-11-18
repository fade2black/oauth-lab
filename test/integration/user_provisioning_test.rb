require "test_helper"

class UserProvisioningTest < ActionDispatch::IntegrationTest
  include FakeEntra

  test "a first login creates a user with the reader and author roles" do
    log_in_as("alice")

    user = User.find_by(oid: "alice", tid: tenant_id)
    assert user
    assert_equal [ "reader", "author" ], user.roles
    assert_equal "alice", user.name # log_in_as sets name: oid
  end

  test "a second login for the same oid+tid reuses the record, refreshing name but not roles" do
    log_in_as("alice")
    user = User.find_by(oid: "alice", tid: tenant_id)
    user.update!(roles: [ "admin", "moderator" ]) # simulates an admin granting roles between logins

    log_in_as("alice")

    assert_equal 1, User.where(oid: "alice", tid: tenant_id).count
    user.reload
    assert_equal [ "admin", "moderator" ], user.roles # roles survive a re-login
    assert_equal "alice", user.name # display fields are still refreshed
  end

  test "a disabled user cannot log in" do
    User.create!(oid: "alice", tid: tenant_id, active: false)

    log_in_as("alice")

    assert_response :forbidden
    get posts_path
    assert_no_match "Log out", response.body
  end

  test "disabling a user ends their existing session on the next request" do
    log_in_as("alice")
    User.find_by(oid: "alice", tid: tenant_id).update!(active: false)

    get new_post_path
    assert_redirected_to root_path # require_login no longer sees a current user
  end
end
