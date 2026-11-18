require "test_helper"

class AuthorizationTest < ActiveSupport::TestCase
  test "the baseline: anyone, including anonymous, reads a post" do
    assert Authorization.allowed?(role: :anonymous, action: :read, resource: :post, owner: false)
    assert Authorization.allowed?(role: :reader, action: :read, resource: :post, owner: false)
    assert Authorization.allowed?(role: :admin, action: :read, resource: :post, owner: false)
  end

  test "only the owning author reads a draft" do
    assert Authorization.allowed?(role: :author, action: :read, resource: :draft, owner: true)
    assert_not Authorization.allowed?(role: :author, action: :read, resource: :draft, owner: false)
    assert_not Authorization.allowed?(role: :editor, action: :read, resource: :draft, owner: true)
    assert_not Authorization.allowed?(role: :anonymous, action: :read, resource: :draft, owner: false)
  end

  test "a reader creates, writes, and deletes only their own comment" do
    assert Authorization.allowed?(role: :reader, action: :create, resource: :comment, owner: false)
    assert Authorization.allowed?(role: :reader, action: :write, resource: :comment, owner: true)
    assert_not Authorization.allowed?(role: :reader, action: :write, resource: :comment, owner: false)
    assert Authorization.allowed?(role: :reader, action: :delete, resource: :comment, owner: true)
    assert_not Authorization.allowed?(role: :reader, action: :delete, resource: :comment, owner: false)
  end

  test "a non-reader role never gets comment grants" do
    %i[anonymous author editor moderator admin].each do |role|
      assert_not Authorization.allowed?(role: role, action: :create, resource: :comment, owner: false)
    end
  end

  test "an author manages only their own draft, including publishing it" do
    assert Authorization.allowed?(role: :author, action: :create, resource: :draft, owner: false)
    assert Authorization.allowed?(role: :author, action: :write, resource: :draft, owner: true)
    assert_not Authorization.allowed?(role: :author, action: :write, resource: :draft, owner: false)
    assert Authorization.allowed?(role: :author, action: :delete, resource: :draft, owner: true)
    assert Authorization.allowed?(role: :author, action: :publish, resource: :draft, owner: true)
    assert_not Authorization.allowed?(role: :author, action: :publish, resource: :draft, owner: false)
  end

  test "an author writes and deletes only their own published post" do
    assert Authorization.allowed?(role: :author, action: :write, resource: :post, owner: true)
    assert_not Authorization.allowed?(role: :author, action: :write, resource: :post, owner: false)
    assert Authorization.allowed?(role: :author, action: :delete, resource: :post, owner: true)
    assert_not Authorization.allowed?(role: :author, action: :delete, resource: :post, owner: false)
  end

  test "an editor writes any published post, but never a draft, and never publishes or deletes" do
    assert Authorization.allowed?(role: :editor, action: :write, resource: :post, owner: false)
    assert Authorization.allowed?(role: :editor, action: :write, resource: :post, owner: true)
    assert_not Authorization.allowed?(role: :editor, action: :write, resource: :draft, owner: true)
    assert_not Authorization.allowed?(role: :editor, action: :publish, resource: :draft, owner: true)
    assert_not Authorization.allowed?(role: :editor, action: :delete, resource: :post, owner: false)
  end

  test "a moderator deletes any comment but cannot write one" do
    assert Authorization.allowed?(role: :moderator, action: :delete, resource: :comment, owner: false)
    assert Authorization.allowed?(role: :moderator, action: :delete, resource: :comment, owner: true)
    assert_not Authorization.allowed?(role: :moderator, action: :write, resource: :comment, owner: true)
  end

  test "an admin manages users and clients, with no ownership gating" do
    assert Authorization.allowed?(role: :admin, action: :read, resource: :user, owner: false)
    assert Authorization.allowed?(role: :admin, action: :write, resource: :user, owner: false)
    assert Authorization.allowed?(role: :admin, action: :read, resource: :client, owner: false)
    assert Authorization.allowed?(role: :admin, action: :create, resource: :client, owner: false)
    assert Authorization.allowed?(role: :admin, action: :write, resource: :client, owner: false)
    assert Authorization.allowed?(role: :admin, action: :delete, resource: :client, owner: false)
  end

  test "an admin has no content authorship or moderation rights (AUTHZ-5)" do
    assert_not Authorization.allowed?(role: :admin, action: :create, resource: :draft, owner: false)
    assert_not Authorization.allowed?(role: :admin, action: :write, resource: :post, owner: false)
    assert_not Authorization.allowed?(role: :admin, action: :delete, resource: :post, owner: false)
    assert_not Authorization.allowed?(role: :admin, action: :create, resource: :comment, owner: false)
    assert_not Authorization.allowed?(role: :admin, action: :delete, resource: :comment, owner: false)
  end

  test "default deny: an unlisted role/action/resource combination is always denied" do
    assert_not Authorization.allowed?(role: :reader, action: :write, resource: :post, owner: true)
    assert_not Authorization.allowed?(role: :reader, action: :delete, resource: :user, owner: false)
    assert_not Authorization.allowed?(role: :anonymous, action: :write, resource: :comment, owner: true)
  end

  test "a user holding several roles gets the union of their grants" do
    assert Authorization.allowed_any?(roles: %w[admin moderator], action: :delete, resource: :comment, owner: false)
    assert_not Authorization.allowed_any?(roles: %w[admin], action: :delete, resource: :comment, owner: false)
    assert Authorization.allowed_any?(roles: %w[reader author], action: :create, resource: :comment)
    assert Authorization.allowed_any?(roles: %w[reader author], action: :create, resource: :draft)
    assert Authorization.allowed_any?(roles: %w[anonymous], action: :read, resource: :post)
  end

  test "combining roles never grants what none of them grants" do
    assert_not Authorization.allowed_any?(roles: %w[reader moderator], action: :write, resource: :post, owner: false)
    assert_not Authorization.allowed_any?(roles: %w[author editor], action: :read, resource: :draft, owner: false)
    assert_not Authorization.allowed_any?(roles: [], action: :read, resource: :user)
  end
end
