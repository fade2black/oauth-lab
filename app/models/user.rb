class User < ApplicationRecord
  ROLES = %w[reader author editor moderator admin].freeze

  # Check-box forms submit a blank entry; duplicates add nothing.
  before_validation { self.roles = Array(roles).compact_blank.uniq }

  validates :oid, :tid, presence: true
  validates :oid, uniqueness: { scope: :tid }
  validates :roles, presence: true
  validate :roles_are_known

  has_many :posts, foreign_key: "author_id", inverse_of: :author
  has_many :comments

  private

  def roles_are_known
    unknown = roles - ROLES
    errors.add(:roles, "include unknown roles: #{unknown.join(', ')}") if unknown.any?
  end
end
