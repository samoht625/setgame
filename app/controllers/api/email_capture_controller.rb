# frozen_string_literal: true

module Api
  # Records when an anonymous player is shown the finish-screen "See where you
  # landed" email prompt, deduplicated per player, Pacific day, and mode.
  class EmailCaptureController < BaseController
    self.row_creating_actions = %w[prompt]

    def prompt
      return head :no_content if current_account

      kind = params[:kind].to_s
      return render json: { error: "invalid_kind" }, status: :unprocessable_entity unless EmailCaptureEvent::KINDS.include?(kind)

      today = DailyPuzzle.today.date
      day = parse_day(params[:day], today)
      return head :no_content unless finished?(kind, day)

      EmailCaptureEvent.record!(player_id: current_player_id, day_on: day, kind: kind, event_type: "shown")
      head :no_content
    end

    private

    # The prompt is only shown on a finished result.
    def finished?(kind, day)
      if kind == "puzzle"
        PuzzleRun.finished.exists?(player_id: current_player_id, puzzle_on: day)
      else
        SoloScore.exists?(player_id: current_player_id, daily_on: day)
      end
    end

    def parse_day(raw, today)
      return today if raw.blank?

      parsed = Date.iso8601(raw.to_s)
      parsed.between?(today - 1.day, today) ? parsed : today
    rescue Date::Error
      today
    end
  end
end
