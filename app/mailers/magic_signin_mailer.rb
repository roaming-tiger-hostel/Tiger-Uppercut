# app/mailers/magic_signin_mailer.rb
class MagicSigninMailer < ApplicationMailer
  def signin_link(user)
    @user = user
    @url = signin_token_url(token: user.generate_token_for(:magic_signin))

    mail to: user.email, subject: "[Tiger Uppercut] 로그인 링크"
  end
end
