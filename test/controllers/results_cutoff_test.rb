# frozen_string_literal: true

require "test_helper"
require "minitest/mock"

# 12:15 AM Pacific is one moment (DailyPuzzle.closes_at): a day stops taking
# runs, its standings are final, the results email is written from them and
# its archive page opens. These hold the three to the same second.
class ResultsCutoffTest < ActionDispatch::IntegrationTest
  DAY = Date.new(2026, 11, 14)
  # 11:50pm Pacific on DAY.
  LATE = Time.utc(2026, 11, 15, 7, 50)
  # 12:15 AM Pacific the day after.
  CUTOFF = Time.utc(2026, 11, 15, 8, 15)

  setup do
    ResendMail.deliveries.clear
    @rose = { "X-Player-Id" => SecureRandom.uuid }
    @other = { "X-Player-Id" => SecureRandom.uuid }
    @late = { "X-Player-Id" => SecureRandom.uuid }
  end

  def subscribe(player_id)
    travel_to(LATE - 30.days) do
      Account.create!(email: "rose@example.com", player_id: player_id, time_zone: "America/Los_Angeles", reminder_enabled: true, reminder_minutes: 480)
    end
  end

  def start_puzzle(headers)
    post "/api/puzzle/games", headers: headers, as: :json
    JSON.parse(response.body)
  end

  def finish_puzzle(started, headers, elapsed_ms:)
    claims = ClassicPuzzle.sets_in(started.fetch("cards")).each_with_index.map { |set, i| { cards: set, t_ms: (i + 1) * elapsed_ms / 6 } }
    post "/api/puzzle/games/#{started.fetch("game_id")}/finish", params: { elapsed_ms: elapsed_ms, claims: claims, misses: 0 }, headers: headers, as: :json
  end

  test "the day's last second takes a run; from 12:15 AM it takes none, the email is due and the archive page is open, with the same standings" do
    assert_equal CUTOFF, DailyPuzzle.closes_at(DAY)
    rose, other, late = travel_to(LATE) { [@rose, @other, @late].map { |headers| start_puzzle(headers) } }

    travel_to(LATE + 5.minutes) do
      finish_puzzle(other, @other, elapsed_ms: 20_000)
      assert_response :success
    end

    travel_to(CUTOFF - 1.second) do
      finish_puzzle(rose, @rose, elapsed_ms: 31_000)
      assert_response :success
      assert_equal CUTOFF - 1.second, PuzzleRun.find(rose.fetch("game_id")).completed_at
    end

    # The run is an account's from here on, one that asked for the results email weeks ago.
    account = subscribe(@rose.fetch("X-Player-Id"))

    travel_to(CUTOFF - 1.second) do
      assert_nil Reminder.due(account), "the email waits for the day to close"
      assert_empty Reminder.run!(pause: 0)
      get "/puzzle/21", headers: @rose
      assert_response :not_found, "and so does the archive page"
      assert_nil ArchivedDay.find("puzzle", "21")
    end

    travel_to(CUTOFF) do
      finish_puzzle(late, @late, elapsed_ms: 15_000)
      assert_response :unprocessable_entity
      assert_equal "day_closed", JSON.parse(response.body).fetch("error")
      assert_nil PuzzleRun.find(late.fetch("game_id")).completed_at

      plan = Reminder.due(account)
      assert_equal ["results", DAY], [plan.email_type, plan.result_on]
      emailed = plan.results.sole
      page = ArchivedDay.find("puzzle", "21").result_for(account.player_id)
      assert_equal [2, 2, 100, 25_500, 20_000], [emailed.rank, emailed.total, emailed.percentile, emailed.median_ms, emailed.best_ms]
      assert_equal page.values_at(:rank, :total, :percentile, :median_ms, :best_ms, :share_token),
                   [emailed.rank, emailed.total, emailed.percentile, emailed.median_ms, emailed.best_ms, emailed.share_token],
                   "the email and the archive page say the same result"

      assert_equal({ sent: 1 }, Reminder.run!(pause: 0).to_h.symbolize_keys)
      assert_includes ResendMail.deliveries.sole[:subject], "#2 of 2"
      get "/puzzle/21", headers: @rose
      assert_response :success
      assert_includes response.body, "2 finishers"
    end

    # Hours on, nothing has moved: every run of the day was in by the cutoff.
    travel_to(CUTOFF + 6.hours) do
      assert PuzzleRun.finished.where(puzzle_on: DAY).all? { |run| run.completed_at < CUTOFF }
      assert_equal DailyStanding.for_player("puzzle", DAY, account.player_id, as_of: CUTOFF), DailyStanding.for_player("puzzle", DAY, account.player_id)
    end
  end

  test "a finish takes its time and its check of the day from one reading of the clock" do
    travel_to(CUTOFF - 1.second) do
      assert_equal CUTOFF - 1.second, DailyPuzzle.record_finish(DAY) { |now| now }
      assert_equal :written, DailyPuzzle.record_finish(nil) { :written }, "a game of no day is always written"
    end
    travel_to(CUTOFF) do
      called = false
      assert_nil DailyPuzzle.record_finish(DAY) { called = true }
      refute called, "a closed day's block is never run"
      assert_equal CUTOFF, DailyPuzzle.record_finish(DAY + 1) { |now| now }, "today takes runs"
    end
  end

  test "the email job lets finishes settle before it reads a standing" do
    subscribe(SecureRandom.uuid)
    order = []
    results_for = ->(*, **) { order << :read; [] }
    DailyPuzzle.stub(:settle_finishes!, -> { order << :settled }) do
      DailyStanding.stub(:results_for, results_for) do
        Reminder.run!(now: CUTOFF, pause: 0)
      end
    end
    assert_equal [:settled, :read], order
  end
end

# The write lock is the database's own, so these run outside a test transaction.
class ResultsCutoffLockTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  DAY = Date.new(2026, 11, 14)

  setup do
    @other = SQLite3::Database.new(ApplicationRecord.connection_db_config.database)
    @other.busy_timeout = 0
  end

  teardown { @other.close }

  def other_can_write?
    @other.execute("BEGIN IMMEDIATE")
    @other.execute("ROLLBACK")
    true
  rescue SQLite3::BusyException
    false
  end

  test "a finish reads the clock holding the database's write lock" do
    assert other_can_write?
    travel_to(DailyPuzzle.closes_at(DAY) - 1.second) do
      held = DailyPuzzle.record_finish(DAY) { !other_can_write? }
      assert held, "nothing else can write between the check of the day and the finish going in"
    end
    assert other_can_write?, "and it is let go after"
  end

  test "settling waits for a finish that is still being written" do
    @other.execute("BEGIN IMMEDIATE")
    settled = false
    waiter = Thread.new do
      DailyPuzzle.settle_finishes!
      settled = true
    end
    sleep 0.3
    refute settled, "a write is in flight"
    @other.execute("COMMIT")
    waiter.join(5)
    assert settled
  end
end
