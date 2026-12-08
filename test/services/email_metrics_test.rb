# frozen_string_literal: true

require "test_helper"

class EmailMetricsTest < ActiveSupport::TestCase
  NOW = Time.utc(2026, 11, 19, 20, 0) # Nov 19, 12:00 PM PST -> completed next-day window ends Nov 17
  DAY_A = Date.new(2026, 11, 17)
  DAY_B = Date.new(2026, 11, 18)

  test "computes finish-screen email capture rate deduplicated per player/day/mode" do
    p1 = SecureRandom.uuid
    p2 = SecureRandom.uuid
    p3 = SecureRandom.uuid
    p4 = SecureRandom.uuid

    # Duplicate shown events for same (player, day, kind) only count once.
    EmailCaptureEvent.record!(player_id: p1, day_on: DAY_A, kind: "puzzle", event_type: "shown")
    EmailCaptureEvent.record!(player_id: p1, day_on: DAY_A, kind: "puzzle", event_type: "shown")
    EmailCaptureEvent.record!(player_id: p2, day_on: DAY_A, kind: "puzzle", event_type: "shown")
    EmailCaptureEvent.record!(player_id: p3, day_on: DAY_A, kind: "daily", event_type: "shown")
    EmailCaptureEvent.record!(player_id: p4, day_on: DAY_B, kind: "puzzle", event_type: "shown")

    EmailCaptureEvent.record!(player_id: p1, day_on: DAY_A, kind: "puzzle", event_type: "confirmed")

    metrics = EmailMetrics.compute(now: NOW)
    assert_equal 4, metrics[:prompts_shown]
    assert_equal 1, metrics[:emails_confirmed]
    assert_equal 25.0, metrics[:capture_rate]
  end

  test "computes next-day return rate for subscribers vs everyone else" do
    sub_return = travel_to(DAY_A.in_time_zone(DailyPuzzle::TIME_ZONE) + 10.hours) do
      Account.create!(email: "s1@example.com", player_id: SecureRandom.uuid, reminder_enabled: true)
    end
    sub_churn = travel_to(DAY_A.in_time_zone(DailyPuzzle::TIME_ZONE) + 10.hours) do
      Account.create!(email: "s2@example.com", player_id: SecureRandom.uuid, reminder_enabled: true)
    end
    anon_return = SecureRandom.uuid
    anon_churn_1 = SecureRandom.uuid
    anon_churn_2 = SecureRandom.uuid

    # All 5 finish on DAY_A (Nov 17).
    [sub_return.player_id, sub_churn.player_id, anon_return, anon_churn_1, anon_churn_2].each do |pid|
      finish_puzzle(DAY_A, pid)
    end

    # Next day (Nov 18): 1 of 2 subscribers returns (50%), 1 of 3 others returns (33.3%).
    finish_puzzle(DAY_B, sub_return.player_id)
    finish_puzzle(DAY_B, anon_return)

    metrics = EmailMetrics.compute(now: NOW)
    assert_equal 2, metrics[:active_subscribers]
    assert_equal({ returned: 1, total: 2, rate: 50.0 }, metrics[:subscribers])
    assert_equal({ returned: 1, total: 3, rate: 33.3 }, metrics[:others])
  end

  private

  def finish_puzzle(date, player_id)
    started = date.in_time_zone(DailyPuzzle::TIME_ZONE) + 14.hours
    PuzzleRun.create!(id: SecureRandom.uuid, player_id: player_id, puzzle_on: date, cards: [],
                      started_at: started, completed_at: started + 45.seconds, elapsed_ms: 45_000)
  end
end
