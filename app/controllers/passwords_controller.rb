# app/controllers/passwords_controller.rb
class PasswordsController < ApplicationController
  allow_unauthenticated_access only: %i[reset_new reset_create reset_edit reset_update]
  rate_limit to: 5, within: 3.minutes, only: :reset_create,
             with: -> { redirect_to password_reset_path, alert: "잠시 후 다시 시도해주세요" }

  # GET /password/new
  def new
    @user = Current.user
  end

  # POST /password
  def create
    @user = Current.user

    if @user.has_password?
      unless @user.authenticate(params[:user][:current_password])
        @user.errors.add(:current_password, "현재 비밀번호가 올바르지 않습니다")
        return render :new, status: :unprocessable_entity
      end
    end

    if @user.update(password_params)
      redirect_to hotels_path, notice: "비밀번호가 설정되었습니다"
    else
      render :new, status: :unprocessable_entity
    end
  end

  # GET /password/reset
  def reset_new
  end

  # POST /password/reset
  def reset_create
    if (user = User.find_by(email: params[:email]))
      if user.has_password?
        PasswordResetMailer.reset_link(user).deliver_later
      end
    end

    redirect_to sign_in_path, notice: "비밀번호 재설정 링크를 이메일로 발송했습니다"
  end

  # GET /password/reset/:token
  def reset_edit
    @user = User.find_by_token_for(:password_reset, params[:token])

    unless @user
      redirect_to password_reset_path, alert: "링크가 만료되었거나 유효하지 않습니다"
    end
  end

  # PATCH /password/reset/:token
  def reset_update
    @user = User.find_by_token_for(:password_reset, params[:token])

    unless @user
      return redirect_to password_reset_path, alert: "링크가 만료되었거나 유효하지 않습니다"
    end

    if @user.update(password_params)
      redirect_to sign_in_path, notice: "비밀번호가 재설정되었습니다"
    else
      render :reset_edit, status: :unprocessable_entity
    end
  end

  private

  def password_params
    params.require(:user).permit(:password, :password_confirmation)
  end
end
