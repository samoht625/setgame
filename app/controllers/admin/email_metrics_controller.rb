# frozen_string_literal: true

require "openssl"

module Admin
  # Private admin-only view for results email capture & retention metrics.
  # Fails closed (404) when SETGAME_ADMIN_TOKEN is unset or blank; otherwise
  # accepts HTTP Basic Auth (any username, password = token), Authorization:
  # Bearer <token>, or X-Admin-Token: <token>.
  class EmailMetricsController < ApplicationController
    REALM = "Set Daily Admin"

    layout false
    before_action :require_admin_token!

    def show
      @metrics = EmailMetrics.compute
      @generated_at = Time.current.in_time_zone(EmailMetrics::ZONE)
      response.headers["Cache-Control"] = "no-store"

      respond_to do |format|
        format.html
        format.json { render json: @metrics.merge(generated_at: @generated_at.iso8601) }
      end
    end

    private

    def require_admin_token!
      expected = ENV["SETGAME_ADMIN_TOKEN"].to_s.strip
      if expected.empty?
        head :not_found
        return
      end

      return if authorized_by_header?(expected) || authorized_by_basic?(expected)

      response.headers["Cache-Control"] = "no-store"
      request_http_basic_authentication(REALM)
    end

    def authorized_by_header?(expected)
      token = bearer_token || request.headers["X-Admin-Token"].to_s
      token.present? && secure_token_match?(token, expected)
    end

    def authorized_by_basic?(expected)
      authenticate_with_http_basic do |_username, password|
        password.present? && secure_token_match?(password, expected)
      end
    end

    def bearer_token
      header = request.authorization.to_s
      match = header.match(/\ABearer\s+(.+)\z/i)
      match && match[1].strip
    end

    def secure_token_match?(provided, expected)
      ActiveSupport::SecurityUtils.secure_compare(
        OpenSSL::Digest::SHA256.digest(provided.to_s),
        OpenSSL::Digest::SHA256.digest(expected.to_s)
      )
    end
  end
end
