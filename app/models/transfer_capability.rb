class TransferCapability < ApplicationRecord
  TOKEN_TTL = 10.minutes

  belongs_to :user
  belongs_to :memo

  enum :direction, { to_cloud: 0, to_local: 1 }

  validates :token_digest, :expires_at, presence: true

  # Plaintext credentials are deliberately returned once and never stored.
  def self.issue!(user:, memo:, direction:)
    token = SecureRandom.urlsafe_base64(32)
    capability = create!(
      user: user, memo: memo, direction: direction,
      token_digest: digest(token), expires_at: TOKEN_TTL.from_now
    )
    [ capability, token ]
  end

  def self.consume(token, direction:)
    capability = find_by(token_digest: digest(token), direction: direction)
    return unless capability&.usable?

    capability.with_lock do
      return unless capability.usable?

      capability.update!(used_at: Time.current)
      capability
    end
  end

  def issue_finalization!
    token = SecureRandom.urlsafe_base64(32)
    update!(finalization_digest: self.class.digest(token), expires_at: TOKEN_TTL.from_now)
    token
  end

  def consume_finalization(token)
    return false unless finalization_digest.present? && ActiveSupport::SecurityUtils.secure_compare(finalization_digest, self.class.digest(token))

    with_lock do
      return false if finalized_at? || expired?
      update!(finalized_at: Time.current)
      true
    end
  end

  def usable?
    used_at.nil? && !expired?
  end

  def expired?
    expires_at <= Time.current
  end

  # Kept public for the authenticated controller lookup; callers never receive
  # the digest in a response.
  def self.digest(token)
    OpenSSL::Digest::SHA256.hexdigest(token.to_s)
  end
end
