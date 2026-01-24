# app/models/user.rb
class User < ApplicationRecord
  has_secure_password validations: false  # 비밀번호 optional

  has_many :sessions, dependent: :destroy

  # Magic link 토큰 (20분 유효)
  generates_token_for :magic_signin, expires_in: 20.minutes

  # 비밀번호 리셋 토큰 (15분 유효)
  generates_token_for :password_reset, expires_in: 15.minutes do
    password_salt&.last(10)
  end

  validates :email, presence: true,
                    uniqueness: { case_sensitive: false },
                    format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :name, presence: true, length: { maximum: 100 }

  # 비밀번호 설정 시에만 validation
  validates :password, length: { minimum: 8 }, if: -> { password.present? }

  # Super Admin은 비밀번호 필수
  validates :password_digest, presence: { message: "Super Admin은 비밀번호가 필수입니다" },
                              if: :is_super_admin?

  normalizes :email, with: ->(e) { e.strip.downcase }

  def has_password?
    password_digest.present?
  end

  # Phase 1: 단순 버전. Phase 2에서 hotel_accesses 기반으로 확장
  def session_duration
    is_super_admin? ? 4.hours : 7.days
  end
end
