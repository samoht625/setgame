# frozen_string_literal: true

require "test_helper"

class DailyStandingTest < ActiveSupport::TestCase
  DAY = Date.new(2026, 11, 10)

  test "ranks against ALL players including anonymous ones, with median, best, and percentile" do
    # 4 anonymous players + 1 account holder on the same Puzzle day.
    times = [19_000, 35_000, 48_000, 72_000, 95_000]
    players = Array.new(5) { SecureRandom.uuid }
    account = Account.create!(email: "player@example.com", player_id: players[2], reminder_enabled: true)

    times.each_with_index do |ms, i|
      PuzzleRun.create!(
        id: SecureRandom.uuid,
        player_id: players[i],
        puzzle_on: DAY,
        cards: ClassicPuzzle.new(DAY).cards,
        started_at: Time.utc(2026, 11, 10, 18),
        completed_at: Time.utc(2026, 11, 10, 18, i + 1),
        elapsed_ms: ms,
        attempts: "hhhhhh"
      )
    end
    # Also add an unfinished run that must not be counted.
    PuzzleRun.create!(
      id: SecureRandom.uuid,
      player_id: SecureRandom.uuid,
      puzzle_on: DAY,
      cards: ClassicPuzzle.new(DAY).cards,
      started_at: Time.utc(2026, 11, 10, 19)
    )

    standing = DailyStanding.for_player("puzzle", DAY, account.player_id)
    assert_equal 3, standing.rank, "ranked 3rd against all 5 finishers (4 anonymous + 1 account)"
    assert_equal 5, standing.total
    assert_equal 60, standing.percentile
    assert_equal "#3 of 5, top 60%", standing.rank_summary
    assert_equal 48_000, standing.elapsed_ms
    assert_equal 48_000, standing.median_ms
    assert_equal 19_000, standing.best_ms
    assert_equal 1, standing.streak
  end

  test "percentile math matches #42 of 310, top 14% and clamps #1 to top 1%" do
    assert_equal 14, DailyStanding.percentile(42, 310)
    assert_equal 1, DailyStanding.percentile(1, 310)
    assert_equal 100, DailyStanding.percentile(310, 310)
  end

  test "even number of finishers averages middle two times for median" do
    assert_equal 50_000, DailyStanding.median([20_000, 40_000, 60_000, 80_000])
    assert_equal 40_000, DailyStanding.median([20_000, 40_000, 60_000])
    assert_nil DailyStanding.median([])
  end

  test "returns nil when player did not finish that day" do
    other = SecureRandom.uuid
    game = SoloGame.create!(id: SecureRandom.uuid, player_id: other, seed: "1", status: "completed",
                            started_at: Time.utc(2026, 11, 10, 18), completed_at: Time.utc(2026, 11, 10, 18, 2), daily_on: DAY)
    SoloScore.create!(solo_game: game, player_id: other, elapsed_ms: 90_000, completed_at: Time.utc(2026, 11, 10, 18, 2), daily_on: DAY)

    assert_nil DailyStanding.for_player("daily", DAY, SecureRandom.uuid)
    assert_empty DailyStanding.results_for(SecureRandom.uuid, DAY)
  end

  test "DailyStatus and PuzzleStatus expose me.yesterday when the player finished yesterday" do
    player_id = SecureRandom.uuid
    anon_fast = SecureRandom.uuid
    travel_to Time.utc(2026, 11, 11, 18) do # Nov 11 Pacific -> yesterday is Nov 10
      PuzzleRun.create!(id: SecureRandom.uuid, player_id: anon_fast, puzzle_on: DAY, cards: ClassicPuzzle.new(DAY).cards,
                        started_at: 1.day.ago, completed_at: 1.day.ago + 20.seconds, elapsed_ms: 20_000)
      PuzzleRun.create!(id: SecureRandom.uuid, player_id: player_id, puzzle_on: DAY, cards: ClassicPuzzle.new(DAY).cards,
                        started_at: 1.day.ago, completed_at: 1.day.ago + 50.seconds, elapsed_ms: 50_000)

      status = PuzzleStatus.for(player_id)
      yesterday = status.dig(:me, :yesterday)
      assert yesterday.present?
      assert_equal "puzzle", yesterday[:kind]
      assert_equal DAY.iso8601, yesterday[:date]
      assert_equal 2, yesterday[:rank]
      assert_equal 2, yesterday[:total]
      assert_equal 50_000, yesterday[:elapsed_ms]
      assert_equal 35_000, yesterday[:median_ms]
      assert_equal 20_000, yesterday[:best_ms]
      assert yesterday[:share_token].present?

      assert_nil DailyStatus.for(player_id).dig(:me, :yesterday)
    end
  end

  test "as_of 12:15 AM PT includes late finishers up to 12:15 AM PT and excludes finishers after 12:15 AM PT" do
    cutoff = ActiveSupport::TimeZone[DailyPuzzle::TIME_ZONE].local(2026, 11, 11, 0, 15)
    early_player = SecureRandom.uuid
    late_before_cutoff = SecureRandom.uuid
    late_after_cutoff = SecureRandom.uuid

    PuzzleRun.create!(id: SecureRandom.uuid, player_id: early_player, puzzle_on: DAY, cards: ClassicPuzzle.new(DAY).cards,
                      started_at: cutoff - 6.hours, completed_at: cutoff - 6.hours + 40.seconds, elapsed_ms: 40_000)
    PuzzleRun.create!(id: SecureRandom.uuid, player_id: late_before_cutoff, puzzle_on: DAY, cards: ClassicPuzzle.new(DAY).cards,
                      started_at: cutoff - 20.minutes, completed_at: cutoff - 5.minutes, elapsed_ms: 25_000)
    PuzzleRun.create!(id: SecureRandom.uuid, player_id: late_after_cutoff, puzzle_on: DAY, cards: ClassicPuzzle.new(DAY).cards,
                      started_at: cutoff - 20.minutes, completed_at: cutoff + 10.minutes, elapsed_ms: 15_000)

    early = DailyStanding.for_player("puzzle", DAY, early_player, as_of: cutoff)
    assert_equal [2, 2, 25_000], [early.rank, early.total, early.best_ms],
                 "includes the 12:10 AM PT finisher, excludes the 12:25 AM PT finisher"

    late_in = DailyStanding.for_player("puzzle", DAY, late_before_cutoff, as_of: cutoff)
    assert_equal [1, 2], [late_in.rank, late_in.total]

    assert_nil DailyStanding.for_player("puzzle", DAY, late_after_cutoff, as_of: cutoff)
  end
end
