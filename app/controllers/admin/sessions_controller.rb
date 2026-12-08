# frozen_string_literal: true

module Admin
  class SessionsController < BaseController
    FAILED_LOGIN_LIMIT = 5
    FAILED_LOGIN_WINDOW = 15.minutes
    RATE_LIMIT_NAME = "admin-login-failed"

    skip_before_action :require_admin_auth!

    def new
      if admin_authenticated?
        return_to = safe_admin_return_path(session.delete(RETURN_TO_SESSION_KEY)) ||
                    safe_admin_return_path(params[:return_to]) ||
                    admin_email_metrics_path
        return redirect_to return_to
      end

      if (safe_param = safe_admin_return_path(params[:return_to]))
        session[RETURN_TO_SESSION_KEY] = safe_param
      end
      @username = "admin"
    end

    def create
      if login_rate_limited?
        @username = submitted_username
        @error = "Too many failed attempts. Try again later."
        return render :new, status: :too_many_requests
      end

      password = params[:password].to_s
      if password.present? && secure_token_match?(password, admin_token)
        RateLimit.clear(RATE_LIMIT_NAME, request.remote_ip)
        return_to = safe_admin_return_path(session[RETURN_TO_SESSION_KEY]) ||
                    safe_admin_return_path(params[:return_to]) ||
                    admin_email_metrics_path
        reset_session
        set_admin_session_cookie!(admin_token)
        redirect_to return_to, status: :see_other
      else
        RateLimit.increment(RATE_LIMIT_NAME, request.remote_ip, within: FAILED_LOGIN_WINDOW)
        @username = submitted_username
        @error = "Invalid credentials."
        render :new, status: :unprocessable_entity
      end
    end

    def destroy
      clear_admin_session_cookie!
      reset_session
      redirect_to admin_login_path, status: :see_other
    end

    private

    def login_rate_limited?
      RateLimit.count(RATE_LIMIT_NAME, request.remote_ip) >= FAILED_LOGIN_LIMIT
    end

    def submitted_username
      params[:username].to_s.presence || "admin"
    end
  end
end
