# frozen_string_literal: true

module Api
  # Optional email sign-in and finish-screen midnight results email capture.
  # The response never says whether an email already has an account.
  class SignInController < BaseController
    # Emails a one-tap sign-in / confirm link.
    def create
      return render json: { error: "unavailable" }, status: :service_unavailable unless SignInMailer.enabled?

      email = Account.normalize_email(params[:email])
      return render json: { error: "invalid_email" }, status: :unprocessable_entity unless email

      results_email = ActiveModel::Type::Boolean.new.cast(params[:results_email])
      reminder = if params[:reminder_minutes].present?
        Reminder.valid_minutes(params[:reminder_minutes])
      elsif results_email
        Reminder::DEFAULT_MINUTES
      end

      capture_source = params[:capture_source].to_s.presence
      capture_kind = params[:capture_kind].to_s.presence
      # Remember this anonymous browser's verified player_id so even opening
      # the confirm link on another device still attaches today's run.
      anonymous_player_id = current_account.nil? && PlayerResolver.anonymous?(current_player_id) ? current_player_id : nil

      record, token = SignInToken.issue_within_limits!(email: email, ip: request.remote_ip,
        return_to: params[:return_to].to_s,
        time_zone: params[:time_zone],
        reminder_minutes: reminder,
        capture_source: capture_source,
        capture_kind: capture_kind,
        player_id: anonymous_player_id
      )
      return render json: { error: "rate_limited" }, status: :too_many_requests unless record

      sent = SignInMailer.deliver(to: email, url: sign_in_url(token: token), results_email: record.results_email?)
      return render json: { error: "send_failed" }, status: :bad_gateway unless sent

      if record.capture_source == "finish" && record.capture_kind.present?
        EmailCaptureEvent.record!(
          player_id: current_player_id,
          day_on: DailyPuzzle.today.date,
          kind: record.capture_kind,
          event_type: "submitted"
        )
      end

      cookies.signed[SignInToken::REQUEST_COOKIE] = secure_cookie(record.id, SignInToken::LIFETIME)
      render json: { ok: true }
    end

    # Signs this browser out and gives it a fresh anonymous player, so the
    # next person on it doesn't play as the account.
    def destroy
      # everywhere=1 ends every session of the account.
      current_account&.account_sessions&.delete_all if params[:everywhere] == "1"
      end_account_session!
      @player_id = SecureRandom.uuid
      remember_player!(@player_id)
      expose_player!(@player_id)
      render json: { ok: true, player_id: @player_id, player_key: PlayerKey.for(@player_id) }
    end

    private

    def sign_in_url(token:)
      base = Rails.env.production? ? ApplicationHelper::SITE_URL : request.base_url
      "#{base}/signin?#{{ token: token }.to_query}"
    end
  end
end
