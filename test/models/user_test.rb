require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "oid and tid are required" do
    user = User.new(role: "reader")
    assert_not user.valid?
    assert_includes user.errors[:oid], "can't be blank"
    assert_includes user.errors[:tid], "can't be blank"
  end

  test "role must be one of the fixed roles" do
    user = User.new(oid: "u1", tid: "t1", role: "superuser")
    assert_not user.valid?
    assert_includes user.errors[:role], "is not included in the list"
  end

  test "oid is unique within a tid" do
    User.create!(oid: "u1", tid: "t1", role: "reader")
    dup = User.new(oid: "u1", tid: "t1", role: "reader")
    assert_not dup.valid?
  end

  test "the same oid can exist in different tenants" do
    User.create!(oid: "u1", tid: "t1", role: "reader")
    other_tenant = User.new(oid: "u1", tid: "t2", role: "reader")
    assert other_tenant.valid?
  end
end
