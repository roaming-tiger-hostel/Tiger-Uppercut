# app/controllers/registrations_controller.rb
class RegistrationsController < ApplicationController
  allow_unauthenticated_access

  def new
    redirect_to hotels_path if authenticated?
    @user = User.new
  end

  def create
    @user = User.new(user_params)

    if @user.save
      MagicSigninMailer.signin_link(@user).deliver_later
      redirect_to sign_in_path, notice: "가입 완료! 로그인 링크를 이메일로 발송했습니다"
    else
      render :new, status: :unprocessable_entity
    end
  end

  private

  def user_params
    params.require(:user).permit(:email, :name)
  end
end
