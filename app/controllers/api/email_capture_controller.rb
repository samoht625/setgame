# frozen_string_literal: true

module Api
  # Records when an anonymous player is shown the finish-screen "See where you
  # landed" email prompt, deduplicated per player, Pacific day, and mode.
  class EmailCaptureController < BaseController
    def prompt
      return head :no_content if current_account

      kind = params[:kind].to_s
      return render json: { error: "invalid_kind" }, status: :unprocessable_entity unless EmailCaptureEvent::KINDS.include?(kind)

      today = DailyPuzzle.today.date
      day = parse_day(params[:day], today)
      EmailCaptureEvent.record!(player_id: current_player_id, day_on: day, kind: kind, event_type: "shown")
      head :no_content
    end

    private

    def parse_day(raw, today)
      return today if raw.blank?

      parsed = Date.iso8601(raw.to_s)
      parsed.between?(today - 1.day, today) ? parsed : today
    rescue Date::Error
      today
    end
  end
end
