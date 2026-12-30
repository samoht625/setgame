# frozen_string_literal: true

module Api
  # Accepts lightweight in-app player feedback. Protected by BaseController's
  # same-origin check, a hidden honeypot field, message length bounds, and
  # tighter per-player and per-IP rate limits.
  class FeedbackController < BaseController
    MAX_PER_PLAYER = 5
    MAX_PER_IP = 10
    RATE_WINDOW = 10.minutes

    before_action :limit_feedback!, only: :create

    def create
      if params[:website].to_s.strip.present?
        return render json: { error: "rejected" }, status: :unprocessable_entity
      end

      feedback = Feedback.new(
        message: params[:message],
        contact: params[:contact],
        player_id: current_player_id,
        path: params[:path],
        mode: params[:mode]
      )

      if feedback.save
        FeedbackAlert.deliver(feedback)
        render json: { ok: true, id: feedback.id, created_at: feedback.created_at.iso8601 }, status: :created
      else
        render json: validation_error_payload(feedback), status: :unprocessable_entity
      end
    end

    private

    def limit_feedback!
      player_limited = RateLimit.exceeded?("feedback-player", current_player_id, to: MAX_PER_PLAYER, within: RATE_WINDOW)
      ip_limited = RateLimit.exceeded?("feedback-ip", request.remote_ip, to: MAX_PER_IP, within: RATE_WINDOW)
      render json: { error: "rate_limited" }, status: :too_many_requests if player_limited || ip_limited
    end

    def validation_error_payload(feedback)
      if feedback.errors.added?(:message, :blank) || feedback.errors.added?(:message, :too_short, count: Feedback::MIN_MESSAGE_LENGTH)
        { error: "message_too_short", min_length: Feedback::MIN_MESSAGE_LENGTH }
      elsif feedback.errors.added?(:message, :too_long, count: Feedback::MAX_MESSAGE_LENGTH)
        { error: "message_too_long", max_length: Feedback::MAX_MESSAGE_LENGTH }
      elsif feedback.errors.added?(:contact, :too_long, count: Feedback::MAX_CONTACT_LENGTH)
        { error: "contact_too_long", max_length: Feedback::MAX_CONTACT_LENGTH }
      else
        { error: "invalid_feedback" }
      end
    end
  end
end
