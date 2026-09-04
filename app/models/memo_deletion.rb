class MemoDeletion < ApplicationRecord
  belongs_to :user

  validates :memo_id, :deleted_at, presence: true
  validates :memo_id, uniqueness: { scope: :user_id }

  scope :after, ->(time) { where("deleted_at > ?", time) }
  scope :through, ->(time) { where(deleted_at: ..time) }
end
