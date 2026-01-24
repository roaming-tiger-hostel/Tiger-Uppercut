# app/controllers/sessions_controller.rb
class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[new create show password_new password_create]
  rate_limit to: 10, within: 3.minutes, only: [ :create, :password_create ],
             with: -> { redirect_to sign_in_path, alert: "잠시 후 다시 시도해주세요" }

  # GET /sign_in
  def new
    redirect_to hotels_path if authenticated?
  end

  # POST /sign_in
  def create
    if (user = User.find_by(email: params[:email]))
      MagicSigninMailer.signin_link(user).deliver_later
    end

    redirect_to sign_in_path, notice: "로그인 링크를 이메일로 발송했습니다"
  end

  # GET /sign_in/:token
  def show
    if (user = User.find_by_token_for(:magic_signin, params[:token]))
      start_new_session_for(user)
      redirect_to after_authentication_url
    else
      redirect_to sign_in_path, alert: "로그인 링크가 만료되었거나 유효하지 않습니다"
    end
  end

  # GET /sign_in/password
  def password_new
    redirect_to hotels_path if authenticated?
  end

  # POST /sign_in/password
  def password_create
    user = User.find_by(email: params[:email])

    if user&.has_password? && user.authenticate(params[:password])
      start_new_session_for(user)
      redirect_to after_authentication_url
    else
      flash.now[:alert] = "이메일 또는 비밀번호가 올바르지 않습니다"
      render :password_new, status: :unprocessable_entity
    end
  end

  # DELETE /sign_out
  def destroy
    terminate_session
    redirect_to sign_in_path, notice: "로그아웃되었습니다"
  end
end
