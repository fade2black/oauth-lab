require "test_helper"

class AdminUsersTest < ActionDispatch::IntegrationTest
  include FakeEntra

  def log_in_with_roles(oid, *roles)
    User.create!(oid: oid, tid: tenant_id, roles: roles)
    log_in_as(oid)
    User.find_by!(oid: oid, tid: tenant_id)
  end

  test "an admin sees the user list" do
    log_in_with_roles("zara", "admin")

    get admin_users_path

    assert_response :success
    assert_match "zara", response.body
  end

  test "every non-admin role is denied the user list (AUTHZ-5)" do
    %w[reader author editor moderator].each do |role|
      log_in_with_roles("user-#{role}", role)
      get admin_users_path
      assert_response :forbidden, "#{role} should be denied"
    end
  end

  test "an admin can grant several roles and disable another user" do
    log_in_with_roles("zara", "admin")
    bob = User.create!(oid: "bob", tid: tenant_id, roles: [ "reader" ])

    get edit_admin_user_path(bob)
    assert_select "input[type=checkbox][value=moderator]"

    patch admin_user_path(bob), params: { user: { roles: [ "", "reader", "moderator" ], active: "0" } }

    assert_redirected_to admin_users_path
    bob.reload
    assert_equal [ "reader", "moderator" ], bob.roles
    assert_not bob.active
  end

  test "an admin cannot change their own roles or status" do
    zara = log_in_with_roles("zara", "admin")

    patch admin_user_path(zara), params: { user: { roles: [ "reader" ], active: "0" } }

    assert_redirected_to admin_users_path
    zara.reload
    assert_equal [ "admin" ], zara.roles
    assert zara.active
  end

  test "an unknown role is rejected" do
    log_in_with_roles("zara", "admin")
    bob = User.create!(oid: "bob", tid: tenant_id, roles: [ "reader" ])

    patch admin_user_path(bob), params: { user: { roles: [ "superuser" ] } }

    assert_response :unprocessable_content
    assert_equal [ "reader" ], bob.reload.roles
  end

  test "a non-admin cannot grant themselves admin (privilege escalation)" do
    mallory = log_in_with_roles("mallory", "moderator")

    patch admin_user_path(mallory), params: { user: { roles: [ "admin" ] } }

    assert_response :forbidden
    assert_equal [ "moderator" ], mallory.reload.roles
  end
end
