class Note < ApplicationRecord
  validates :owner_tid, :owner_oid, presence: true
  validates :body, presence: true, length: { maximum: 1000 }
end
