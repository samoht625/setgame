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
    assert_equal 35_000, standing.p25_ms
    assert_equal 72_000, standing.p75_ms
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

  test "day_stats computes best, median and Q1-Q3 across dates in one query and respects small-sample thresholds" do
    samples = {
      DAY - 3 => [60_000],                                                 # n=1: best only
      DAY - 2 => [40_000, 80_000],                                         # n=2: best only
      DAY - 1 => [30_000, 50_000, 90_000],                                 # n=3: best + median
      DAY     => [20_000, 40_000, 60_000, 100_000],                        # n=4: interpolated Q1/Q3
      DAY + 1 => [10_000, 20_000, 30_000, 40_000, 50_000, 90_000]          # n=6: interpolated Q1/Q3
    }
    samples.each do |date, times|
      times.each_with_index do |ms, i|
        PuzzleRun.create!(
          id: SecureRandom.uuid, player_id: SecureRandom.uuid, puzzle_on: date,
          cards: ClassicPuzzle.new(date).cards, started_at: Time.utc(2026, 11, 10, 18),
          completed_at: Time.utc(2026, 11, 10, 18, i + 1), elapsed_ms: ms
        )
      end
    end

    stats = DailyStanding.day_stats("puzzle", samples.keys + [DAY + 2])
    assert_nil stats[DAY + 2], "empty day is omitted"

    d1 = stats[DAY - 3]
    assert_equal [1, 60_000, 60_000, nil, nil], [d1.count, d1.best_ms, d1.median_ms, d1.p25_ms, d1.p75_ms]
    refute d1.show_median?
    refute d1.show_quartiles?
    assert_nil DailyStanding.serialize_distribution(d1)

    d2 = stats[DAY - 2]
    assert_equal [2, 40_000, 60_000, nil, nil], [d2.count, d2.best_ms, d2.median_ms, d2.p25_ms, d2.p75_ms]
    refute d2.show_median?
    assert_nil DailyStanding.serialize_distribution(d2)

    d3 = stats[DAY - 1]
    assert_equal [3, 30_000, 50_000, nil, nil], [d3.count, d3.best_ms, d3.median_ms, d3.p25_ms, d3.p75_ms]
    assert d3.show_median?
    refute d3.show_quartiles?
    assert_nil d3.difficulty, "fewer than 5 historical closed days are left unrated"
    assert_equal({ count: 3, best_ms: 30_000, median_ms: 50_000, p25_ms: nil, p75_ms: nil, difficulty: nil }, DailyStanding.serialize_distribution(d3))

    d4 = stats[DAY]
    # n=4: pos(0.25)=0.75 -> 20k + 0.75*(20k) = 35k; median = 50k; pos(0.75)=2.25 -> 60k + 0.25*(40k) = 70k
    assert_equal [4, 20_000, 50_000, 35_000, 70_000], [d4.count, d4.best_ms, d4.median_ms, d4.p25_ms, d4.p75_ms]
    assert d4.show_median?
    assert d4.show_quartiles?

    d6 = stats[DAY + 1]
    # n=6: pos(0.25)=1.25 -> 20k + 0.25*(10k) = 22_500; median = 35k; pos(0.75)=3.75 -> 40k + 0.75*(10k) = 47_500
    assert_equal [6, 10_000, 35_000, 22_500, 47_500], [d6.count, d6.best_ms, d6.median_ms, d6.p25_ms, d6.p75_ms]
  end

  test "closed days are computed once and recomputed only when one changes" do
    travel_to Time.utc(2026, 11, 12, 20) do
      run = PuzzleRun.create!(id: SecureRandom.uuid, player_id: SecureRandom.uuid, puzzle_on: DAY, cards: ClassicPuzzle.new(DAY).cards,
                              started_at: 2.days.ago, completed_at: 2.days.ago, elapsed_ms: 20_000)
      first = DailyStanding.closed_days("puzzle", DailyPuzzle.last_closed_date)
      assert_same first, DailyStanding.closed_days("puzzle", DailyPuzzle.last_closed_date)
      assert_equal DailyStanding.day_stats("puzzle", [DAY], baseline_through: DailyPuzzle.last_closed_date), DailyStanding.day_stats("puzzle", [DAY])

      run.destroy!
      assert_empty DailyStanding.day_stats("puzzle", [DAY])
    end
  end

  test "day_stats rates days Easy, Medium, or Hard separately per mode once enough historical closed days exist" do
    travel_to Time.utc(2026, 11, 20, 20) do # Nov 20 PT -> last closed date is Nov 19
      # 6 closed Puzzle days with medians 40s, 60s, 90s, 110s, 150s, 190s -> 2 Easy, 2 Medium, 2 Hard
      puzzle_medians = {
        Date.new(2026, 11, 14) => 40_000,
        Date.new(2026, 11, 15) => 60_000,
        Date.new(2026, 11, 16) => 90_000,
        Date.new(2026, 11, 17) => 110_000,
        Date.new(2026, 11, 18) => 150_000,
        Date.new(2026, 11, 19) => 190_000
      }
      puzzle_medians.each do |date, med|
        [med - 15_000, med, med + 15_000, med + 30_000].each_with_index do |ms, i|
          PuzzleRun.create!(
            id: SecureRandom.uuid, player_id: SecureRandom.uuid, puzzle_on: date,
            cards: ClassicPuzzle.new(date).cards, started_at: date.to_time + 12.hours,
            completed_at: date.to_time + 12.hours + (i + 1).minutes, elapsed_ms: ms
          )
        end
      end
      # A closed Puzzle day with only 2 finishers must remain unrated.
      low_day = Date.new(2026, 11, 13)
      [35_000, 55_000].each_with_index do |ms, i|
        PuzzleRun.create!(
          id: SecureRandom.uuid, player_id: SecureRandom.uuid, puzzle_on: low_day,
          cards: ClassicPuzzle.new(low_day).cards, started_at: low_day.to_time + 12.hours,
          completed_at: low_day.to_time + 12.hours + (i + 1).minutes, elapsed_ms: ms
        )
      end

      # Only 3 closed Daily Deal days (< MIN_RATING_DAYS): Daily Deal stays unrated independently of Puzzle history.
      [Date.new(2026, 11, 17), Date.new(2026, 11, 18), Date.new(2026, 11, 19)].each do |date|
        [150_000, 200_000, 250_000].each_with_index do |ms, i|
          pid = SecureRandom.uuid
          game = SoloGame.create!(id: SecureRandom.uuid, player_id: pid, seed: "1", status: "completed", started_at: date.to_time + 12.hours, daily_on: date)
          SoloScore.create!(solo_game: game, player_id: pid, elapsed_ms: ms, completed_at: date.to_time + 12.hours + (i + 1).minutes, daily_on: date)
        end
      end

      puzzle_stats = DailyStanding.day_stats("puzzle", puzzle_medians.keys + [low_day])
      assert_equal "easy", puzzle_stats[Date.new(2026, 11, 14)].difficulty
      assert_equal "easy", puzzle_stats[Date.new(2026, 11, 15)].difficulty
      assert_equal "medium", puzzle_stats[Date.new(2026, 11, 16)].difficulty
      assert_equal "medium", puzzle_stats[Date.new(2026, 11, 17)].difficulty
      assert_equal "hard", puzzle_stats[Date.new(2026, 11, 18)].difficulty
      assert_equal "hard", puzzle_stats[Date.new(2026, 11, 19)].difficulty
      assert_nil puzzle_stats[low_day].difficulty, "2-finisher day stays unrated"

      daily_stats = DailyStanding.day_stats("daily", [Date.new(2026, 11, 19)])
      assert_nil daily_stats[Date.new(2026, 11, 19)].difficulty, "Daily Deal has fewer than 5 rated days"

      assert_equal "medium", DailyStanding.classify_difficulty(100_000, easy_max_ms: 100_000, hard_min_ms: 100_000)
    end
  end
end
