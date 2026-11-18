# Static encoding of the permission matrix in docs/security-requirements.md.
# A permission is <role, action, resource, scope>; scope :own only matches when
# the acting principal owns the record, :any matches regardless.
class Authorization
  GRANTS = [
    { role: :any,       action: :read,    resource: :post,      scope: :any },
    { role: :author,    action: :read,    resource: :draft,     scope: :own },
    { role: :reader,    action: :create,  resource: :comment,   scope: :any },
    { role: :reader,    action: :write,   resource: :comment,   scope: :own },
    { role: :reader,    action: :delete,  resource: :comment,   scope: :own },
    { role: :author,    action: :create,  resource: :draft,     scope: :any },
    { role: :author,    action: :write,   resource: :draft,     scope: :own },
    { role: :author,    action: :delete,  resource: :draft,     scope: :own },
    { role: :author,    action: :publish, resource: :draft,     scope: :own },
    { role: :author,    action: :write,   resource: :post,      scope: :own },
    { role: :author,    action: :delete,  resource: :post,      scope: :own },
    { role: :editor,    action: :write,   resource: :post,      scope: :any },
    { role: :moderator, action: :delete,  resource: :comment,   scope: :any },
    { role: :admin,     action: :read,    resource: :user,      scope: :any },
    { role: :admin,     action: :write,   resource: :user,      scope: :any },
    { role: :admin,     action: :read,    resource: :client,    scope: :any },
    { role: :admin,     action: :create,  resource: :client,    scope: :any },
    { role: :admin,     action: :write,   resource: :client,    scope: :any },
    { role: :admin,     action: :delete,  resource: :client,    scope: :any }
  ].freeze

  # A user may hold several roles: the request is allowed if any one of them
  # has a matching grant (the union of their grants).
  def self.allowed_any?(roles:, action:, resource:, owner: false)
    roles.any? { |role| allowed?(role: role.to_sym, action:, resource:, owner:) }
  end

  def self.allowed?(role:, action:, resource:, owner: false)
    GRANTS.any? do |grant|
      (grant[:role] == :any || grant[:role] == role) &&
        grant[:action] == action &&
        grant[:resource] == resource &&
        (grant[:scope] == :any || owner)
    end
  end
end
