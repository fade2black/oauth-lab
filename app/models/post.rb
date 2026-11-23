class Post < ApplicationRecord
  STATUSES = %w[draft published].freeze

  belongs_to :author, class_name: "User"
  has_many :comments, dependent: :destroy

  validates :title, :body, presence: true
  validates :status, presence: true, inclusion: { in: STATUSES }

  scope :published, -> { where(status: "published") }
  scope :draft, -> { where(status: "draft") }

  # Published posts whose title or body contains the text (INPUT-1, INPUT-2).
  # The text reaches the database only as the bound parameter :pattern, and
  # sanitize_sql_like escapes % and _ so they match only themselves.
  def self.search(text)
    pattern = "%#{sanitize_sql_like(text)}%"
    published
      .where("title ILIKE :pattern OR body ILIKE :pattern", pattern: pattern)
      .order(created_at: :desc)
      .limit(10)
  end
end
