require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "oid and tid are required" do
    user = User.new(roles: [ "reader" ])
    assert_not user.valid?
    assert_includes user.errors[:oid], "can't be blank"
    assert_includes user.errors[:tid], "can't be blank"
  end

  test "every role must be one of the fixed roles" do
    user = User.new(oid: "u1", tid: "t1", roles: [ "reader", "superuser" ])
    assert_not user.valid?
    assert_includes user.errors[:roles], "include unknown roles: superuser"
  end

  test "a user must hold at least one role" do
    user = User.new(oid: "u1", tid: "t1", roles: [])
    assert_not user.valid?
    assert_includes user.errors[:roles], "can't be blank"
  end

  test "a user can hold several roles; blanks and duplicates are dropped" do
    user = User.create!(oid: "u1", tid: "t1", roles: [ "", "admin", "moderator", "admin" ])
    assert_equal [ "admin", "moderator" ], user.roles
  end

  test "a new user defaults to the reader and author roles" do
    assert_equal [ "reader", "author" ], User.create!(oid: "u1", tid: "t1").roles
  end

  test "oid is unique within a tid" do
    User.create!(oid: "u1", tid: "t1", roles: [ "reader" ])
    dup = User.new(oid: "u1", tid: "t1", roles: [ "reader" ])
    assert_not dup.valid?
  end

  test "the same oid can exist in different tenants" do
    User.create!(oid: "u1", tid: "t1", roles: [ "reader" ])
    other_tenant = User.new(oid: "u1", tid: "t2", roles: [ "reader" ])
    assert other_tenant.valid?
  end
end
