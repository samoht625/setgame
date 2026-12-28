# frozen_string_literal: true

require "openssl"
require "uri"

module Admin
  # Base controller for private admin pages.
  # Fails closed (404) when SETGAME_ADMIN_TOKEN is unset or too short; otherwise
  # authenticates browser sessions via a signed HttpOnly cookie (set through
  # /admin/login) and API/JSON requests via Authorization: Bearer <token> or
  # X-Admin-Token: <token>.
  class BaseController < ApplicationController
    ADMIN_COOKIE = :setgame_admin
    ADMIN_SESSION_TTL = 30.days
    RETURN_TO_SESSION_KEY = :admin_return_to
    MIN_TOKEN_LENGTH = 32
    FAILED_LOGIN_LIMIT = 5
    FAILED_LOGIN_WINDOW = 15.minutes
    RATE_LIMIT_NAME = "admin-login-failed"
    GENERATION_KEY = "admin_session_generation"

    layout false

    before_action :set_admin_security_headers
    before_action :require_admin_configured!
    before_action :require_admin_auth!

    private

    def set_admin_security_headers
      response.headers["Cache-Control"] = "no-store"
      response.headers["X-Robots-Tag"] = "noindex, nofollow"
    end

    def require_admin_configured!
      return unless admin_token.empty?

      head :not_found
    end

    def require_admin_auth!
      return if admin_authenticated?
      return head :too_many_requests if @header_limited

      respond_to do |format|
        format.html do
          store_admin_return_path!
          redirect_to admin_login_path
        end
        format.any do
          head :unauthorized
        end
      end
    end

    def admin_token
      token = ENV["SETGAME_ADMIN_TOKEN"].to_s.strip
      token.length >= MIN_TOKEN_LENGTH ? token : ""
    end

    def login_rate_limited?
      RateLimit.count(RATE_LIMIT_NAME, request.remote_ip) >= FAILED_LOGIN_LIMIT
    end

    def admin_authenticated?
      expected = admin_token
      return false if expected.empty?

      authorized_by_cookie?(expected) || authorized_by_header?(expected)
    end

    def authorized_by_cookie?(expected)
      cookie_value = cookies.signed[ADMIN_COOKIE].to_s
      cookie_value.present? && secure_token_match?(cookie_value, admin_cookie_digest(expected))
    end

    def authorized_by_header?(expected)
      token = bearer_token || request.headers["X-Admin-Token"].to_s
      return false if token.blank?

      if login_rate_limited?
        @header_limited = true
        return false
      end
      return true if secure_token_match?(token, expected)

      RateLimit.increment(RATE_LIMIT_NAME, request.remote_ip, within: FAILED_LOGIN_WINDOW)
      false
    end

    def bearer_token
      header = request.authorization.to_s
      match = header.match(/\ABearer\s+(.+)\z/i)
      match && match[1].strip
    end

    def set_admin_session_cookie!(token)
      cookies.signed[ADMIN_COOKIE] = {
        value: admin_cookie_digest(token),
        expires: ADMIN_SESSION_TTL.from_now,
        path: "/admin",
        httponly: true,
        same_site: :lax,
        secure: admin_cookie_secure?
      }
    end

    # Signing out ends every admin session, so a copied cookie stops working.
    def revoke_admin_sessions!
      SiteSetting.upsert({ key: GENERATION_KEY, value: SecureRandom.hex(16) }, unique_by: :key)
    end

    def clear_admin_session_cookie!
      cookies.delete(
        ADMIN_COOKIE,
        path: "/admin",
        httponly: true,
        same_site: :lax,
        secure: admin_cookie_secure?
      )
    end

    def admin_cookie_secure?
      Rails.env.production? || request.ssl?
    end

    def admin_cookie_digest(token)
      OpenSSL::HMAC.hexdigest("SHA256", token, "setgame-admin-session-v2:#{SiteSetting.get(GENERATION_KEY)}")
    end

    def secure_token_match?(provided, expected)
      ActiveSupport::SecurityUtils.secure_compare(
        OpenSSL::Digest::SHA256.digest(provided.to_s),
        OpenSSL::Digest::SHA256.digest(expected.to_s)
      )
    end

    def store_admin_return_path!
      return unless request.get? || request.head?

      safe_path = safe_admin_return_path(request.fullpath)
      session[RETURN_TO_SESSION_KEY] = safe_path if safe_path
    end

    def safe_admin_return_path(raw)
      path = raw.to_s
      return nil if path.empty?
      return nil if path.include?("\\") || path.match?(/[\x00-\x1f\x7f]/)
      return nil unless path.match?(%r{\A/admin(?:/|\?|\z)})

      uri = URI.parse(path)
      return nil if uri.scheme || uri.host
      return nil if uri.path.include?("//") || uri.path.split("/").include?("..")
      return nil if uri.path.match?(%r{\A/admin/(?:login|logout)(?:/|\z)})

      path
    rescue URI::InvalidURIError
      nil
    end
  end
end
