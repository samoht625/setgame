# frozen_string_literal: true

require "test_helper"

class SoloReplayVerifierTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 10, 3, 12)
    @player_id = SecureRandom.uuid
    @game = DailyPuzzle.today.start_ranked_game(@player_id)
    @events = play_to_completion(@game.seed.to_i).map { |event| event.merge(t_ms: event[:t_ms] * 2) }
    @elapsed = @events.last[:t_ms]
    @game.update!(started_at: (@elapsed / 1000.0 + 5).seconds.ago)
  end

  test "a complete replay passes" do
    assert_equal({ ok: true }, verify)
  end

  test "rejects games that can't be scored" do
    assert_rejected "game_not_found", solo_game: nil
    assert_rejected "wrong_player", player_id: SecureRandom.uuid

    @game.status = "completed"
    assert_rejected "already_completed"
    @game.status = "expired"
    assert_rejected "expired"
    @game.status = "open"

    @game.rules_version = SoloGame::RULES_VERSION + 1
    assert_rejected "unsupported_rules_version"
    @game.rules_version = SoloGame::RULES_VERSION

    @game.daily_on -= 2
    assert_rejected "day_closed"
  end

  test "rejects implausible times" do
    assert_rejected "invalid_elapsed", elapsed_ms: 10_000
    assert_rejected "invalid_elapsed", elapsed_ms: "soon"
    assert_rejected "wall_clock_exceeded", elapsed_ms: @elapsed + 60_000
    assert_rejected "elapsed_mismatch", elapsed_ms: @elapsed + 1_000

    @game.started_at = 1.hour.ago
    assert_rejected "stale_submission"
    @game.daily_on = nil
    assert verify[:ok], "practice runs may be sent later"
  end

  test "rejects malformed or incomplete events" do
    assert_rejected "no_claims", events: []
    assert_rejected "pause_not_allowed", events: [{ type: "pause" }]
    assert_rejected "invalid_event", events: [{ type: "undo" }]
    assert_rejected "invalid_claim", events: [{ type: "claim", cards: [1, 2], t_ms: 0 }]
    assert_rejected "invalid_timestamp", events: [@events.first.merge(t_ms: -1)]
    assert_rejected "timestamps_not_increasing", events: [@events.first, @events.second.merge(t_ms: @events.first[:t_ms] + 50)]
    assert_rejected "game_not_complete", events: @events.first(@events.length - 1), elapsed_ms: @events[-2][:t_ms]
    assert_rejected "verification_error", events: ["claim"]
    refute verify(events: [@events.first.merge(cards: [1, 1, 1]), *@events.drop(1)])[:ok]
  end

  private

  def verify(solo_game: @game, player_id: @player_id, elapsed_ms: @elapsed, events: @events)
    SoloReplay::Verifier.new(solo_game: solo_game, player_id: player_id, elapsed_ms: elapsed_ms, events: events).call
  end

  def assert_rejected(code, **args)
    assert_equal({ ok: false, error: code }, verify(**args))
  end
end
