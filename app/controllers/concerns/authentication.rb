# app/controllers/concerns/authentication.rb
module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :require_authentication
    helper_method :authenticated?
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
    end
  end

  private

  def authenticated?
    Current.session.present?
  end

  def require_authentication
    resume_session || request_authentication
  end

  def resume_session
    session_record = Session.includes(:user).find_by(id: cookies.signed[:session_id])

    if session_record&.active?
      Current.session = session_record
    elsif session_record&.expired?
      session_record.destroy
      cookies.delete(:session_id)
      nil
    end
  end

  def request_authentication
    session[:return_to_after_authenticating] = request.url
    redirect_to sign_in_path, alert: "로그인이 필요합니다"
  end

  def after_authentication_url
    session.delete(:return_to_after_authenticating) || hotels_path
  end

  def start_new_session_for(user)
    user.sessions.create!(
      ip_address: request.remote_ip,
      user_agent: request.user_agent,
      expires_at: user.session_duration.from_now
    ).tap do |session_record|
      Current.session = session_record
      cookies.signed.permanent[:session_id] = {
        value: session_record.id,
        httponly: true,
        same_site: :lax,
        secure: Rails.env.production?
      }
    end
  end

  def terminate_session
    Current.session&.destroy
    cookies.delete(:session_id)
  end
end
