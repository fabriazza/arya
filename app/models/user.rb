class User < ApplicationRecord
  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable

  has_many :memos, dependent: :destroy
  has_many :memo_deletions, dependent: :destroy

  THEME_PREFERENCES = %w[device light dark].freeze

  validates :theme_preference, inclusion: { in: THEME_PREFERENCES }
end
