# frozen_string_literal: true

require "test_helper"

class Api::EmailCaptureControllerTest < ActionDispatch::IntegrationTest
  test "records finish-screen prompt impression idempotently for anonymous players" do
    player_id = SecureRandom.uuid
    get "/api/puzzle", headers: { "X-Player-Id" => player_id }
    key = response.headers["X-Player-Key"]

    post "/api/email_capture/prompt", params: { kind: "puzzle" }, headers: { "X-Player-Id" => player_id, "X-Player-Key" => key }, as: :json
    assert_response :no_content
    assert_empty EmailCaptureEvent.all, "only a player who finished is shown the prompt"

    today = DailyPuzzle.today.date
    PuzzleRun.create!(id: SecureRandom.uuid, player_id: player_id, puzzle_on: today, cards: ClassicPuzzle.new(today).cards,
                      started_at: 2.minutes.ago, completed_at: Time.current, elapsed_ms: 48_000)

    post "/api/email_capture/prompt", params: { kind: "puzzle" }, headers: { "X-Player-Id" => player_id, "X-Player-Key" => key }, as: :json
    assert_response :no_content
    post "/api/email_capture/prompt", params: { kind: "puzzle" }, headers: { "X-Player-Id" => player_id, "X-Player-Key" => key }, as: :json
    assert_response :no_content

    assert_equal 1, EmailCaptureEvent.where(event_type: "shown", kind: "puzzle").count
    assert_equal player_id, EmailCaptureEvent.sole.player_id
  end

  test "prompt impressions share the row-creating rate limit" do
    Api::BaseController::CREATES_PER_MINUTE.times { post "/api/email_capture/prompt", params: { kind: "puzzle" }, as: :json }
    post "/api/email_capture/prompt", params: { kind: "puzzle" }, as: :json
    assert_response :too_many_requests
  end

  test "rejects unknown mode kinds" do
    post "/api/email_capture/prompt", params: { kind: "practice" }, as: :json
    assert_response :unprocessable_entity
    assert_empty EmailCaptureEvent.all
  end
end
