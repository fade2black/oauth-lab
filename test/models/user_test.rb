require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "sub and iss are required" do
    user = User.new(roles: [ "reader" ])
    assert_not user.valid?
    assert_includes user.errors[:sub], "can't be blank"
    assert_includes user.errors[:iss], "can't be blank"
  end

  test "every role must be one of the fixed roles" do
    user = User.new(sub: "u1", iss: "t1", roles: [ "reader", "superuser" ])
    assert_not user.valid?
    assert_includes user.errors[:roles], "include unknown roles: superuser"
  end

  test "a user must hold at least one role" do
    user = User.new(sub: "u1", iss: "t1", roles: [])
    assert_not user.valid?
    assert_includes user.errors[:roles], "can't be blank"
  end

  test "a user can hold several roles; blanks and duplicates are dropped" do
    user = User.create!(sub: "u1", iss: "t1", roles: [ "", "admin", "moderator", "admin" ])
    assert_equal [ "admin", "moderator" ], user.roles
  end

  test "a new user defaults to the reader and author roles" do
    assert_equal [ "reader", "author" ], User.create!(sub: "u1", iss: "t1").roles
  end

  test "sub is unique within a iss" do
    User.create!(sub: "u1", iss: "t1", roles: [ "reader" ])
    dup = User.new(sub: "u1", iss: "t1", roles: [ "reader" ])
    assert_not dup.valid?
  end

  test "the same sub can exist in different user pools" do
    User.create!(sub: "u1", iss: "t1", roles: [ "reader" ])
    other_pool = User.new(sub: "u1", iss: "t2", roles: [ "reader" ])
    assert other_pool.valid?
  end
end
