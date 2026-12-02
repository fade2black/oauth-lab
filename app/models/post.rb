class Post < ApplicationRecord
  STATUSES = %w[draft published].freeze

  belongs_to :author, class_name: "User"
  has_many :comments, dependent: :destroy

  validates :title, :body, presence: true
  validates :status, presence: true, inclusion: { in: STATUSES }

  scope :published, -> { where(status: "published") }
  scope :draft, -> { where(status: "draft") }

  def self.search(text)
    published
      .where("title ILIKE '%#{text}%' OR body ILIKE '%#{text}%'")
      .order(created_at: :desc)
      .limit(10)
  end
end
