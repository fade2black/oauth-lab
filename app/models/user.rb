class User < ApplicationRecord
  ROLES = %w[reader author editor moderator admin].freeze

  validates :oid, :tid, presence: true
  validates :oid, uniqueness: { scope: :tid }
  validates :role, presence: true, inclusion: { in: ROLES }
  
  has_many :posts, foreign_key: "author_id", inverse_of: :author
  has_many :comments
end
