class ApiClient < ApplicationRecord
  validates :client_id, presence: true, uniqueness: true
  validates :secret_digest, presence: true
  validates :role, presence: true, inclusion: { in: User::ROLES }
  SECRET_LIFETIME = 90.days

  scope :active, -> { where(active: true) }

  class << self
    # Admin-only provisioning (AUTHZ matrix: admin create client). Stores only
    # the secret's hash; the plaintext is returned here and nowhere else (SEC-3).

    def issue!(role:)
      secret = SecureRandom.hex(32)
      client = create!(
        role:,
        client_id: SecureRandom.hex(16),
        secret_digest: digest(secret),
        secret_expires_at: SECRET_LIFETIME.from_now
      )
      [ client, secret ]
    end

    # Constant-time secret check; rejects inactive or expired clients (SEC-3, SEC-6).
    def authenticate(client_id:, client_secret:)
      # A missing or non-string secret must fail like a wrong one, not crash (CWE-204).
      return nil unless client_secret.is_a?(String) && client_secret.present?

      client = active.find_by(client_id: client_id)
      return nil unless client
      return nil if client.secret_expires_at.past?
      return nil unless ActiveSupport::SecurityUtils.secure_compare(digest(client_secret), client.secret_digest)

      client
    end

    def digest(secret)
      Digest::SHA256.hexdigest(secret)
    end
  end

  def rotate_secret!
    secret = SecureRandom.hex(32)
    update!(secret_digest: self.class.digest(secret), secret_expires_at: SECRET_LIFETIME.from_now)
    secret
  end

  def revoke!
    update!(active: false)
  end
end
