class User < ApplicationRecord
  ROLES = %w[reader author editor moderator admin].freeze

  validates :oid, :tid, presence: true
  validates :oid, uniqueness: { scope: :tid }
  validates :role, presence: true, inclusion: { in: ROLES }
end
