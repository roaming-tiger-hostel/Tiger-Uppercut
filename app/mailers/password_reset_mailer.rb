# app/mailers/password_reset_mailer.rb
class PasswordResetMailer < ApplicationMailer
  def reset_link(user)
    @user = user
    @url = password_reset_token_url(token: user.generate_token_for(:password_reset))

    mail to: user.email, subject: "[Tiger Uppercut] 비밀번호 재설정"
  end
end
