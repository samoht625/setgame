# frozen_string_literal: true

require "test_helper"

class PerformanceBoardTest < ActiveSupport::TestCase
  THROUGH = Date.new(2026, 12, 20)

  setup do
    [SoloScore, SoloGame, PuzzleRun].each(&:delete_all)
    SiteSetting.delete_all
    DailyPuzzle.reset_launch_date!
  end

  test "scores each finish by the share of the day's other finishers it beat" do
    5.times do |i|
      day = THROUGH - i
      # Ada wins a field of 3 on even days and comes second of 5 on odd ones.
      if i.even?
        puzzle(day, "ada", 10, "Ada")
        puzzle(day, "bo", 20, "Bo")
        puzzle(day, "cy", 30)
      else
        puzzle(day, "bo", 10, "Bo")
        puzzle(day, "ada", 20, "Ada")
        %w[cy di ed].each_with_index { |p, j| puzzle(day, p, 30 + j) }
      end
    end

    rows = board("recent", "puzzle")[:rows]
    assert_equal ["Ada", "Bo", nil], rows.map { |r| r[:name] }
    assert_equal [90.0, 70.0, 20.0], rows.map { |r| r[:score] }, "Ada: (3×100 + 2×75) / 5; Bo: (3×50 + 2×100) / 5; cy: (2×50) / 5"
    assert_equal [3, 2, 0], rows.map { |r| r[:wins] }
    assert_equal [5, 5, 5], rows.map { |r| r[:days] }
    assert_equal [1, 2, 3], rows.map { |r| r[:rank] }
    assert_equal [THROUGH - 4, 100], rows.first[:form].first
    assert_equal({ "puzzle" => 3 }, board("recent", "puzzle")[:needed]["di"])
  end

  test "leaves out open days, thin fields, unfinished runs and days before launch" do
    4.times { |i| field(:puzzle, THROUGH - i) }
    field(:puzzle, THROUGH + 1)
    field(:puzzle, ClassicPuzzle::LAUNCH_DATE - 1)
    puzzle(THROUGH - 10, "ada", 10)
    puzzle(THROUGH - 10, "bo", 20)
    PuzzleRun.create!(id: SecureRandom.uuid, player_id: "ada", puzzle_on: THROUGH - 11, cards: [], started_at: Time.current)

    assert_empty board("all", "puzzle")[:rows]
    assert_equal({ "puzzle" => 1 }, board("all", "puzzle")[:needed]["ada"])
  end

  test "the recent window holds the last 30 closed days" do
    5.times { |i| field(:daily, THROUGH - 29 - i) }

    assert_empty board("recent", "daily")[:rows]
    assert_equal({ "daily" => 4 }, board("recent", "daily")[:needed]["ada"])
    assert_equal 3, board("all", "daily")[:rows].length
  end

  test "the combined board weighs both games equally and needs the minimum in each" do
    10.times { |i| field(:puzzle, THROUGH - i) }
    5.times do |i|
      daily(THROUGH - i, "bo", 10, "Bo")
      daily(THROUGH - i, "ada", 20, "Ada")
      daily(THROUGH - i, "di", 30)
    end

    combined = board("recent", "combined")
    assert_equal [["Ada", 75.0], ["Bo", 75.0]], combined[:rows].map { |r| r.values_at(:name, :score) }
    assert_equal({ "puzzle" => 100.0, "daily" => 50.0 }, combined[:rows].first[:scores])
    assert_equal 10, combined[:rows].first[:days], "a day with both games is one day"
    assert_equal({ "daily" => 5 }, combined[:needed]["cy"])
  end

  test "shows a player's latest public name" do
    5.times { |i| field(:puzzle, THROUGH - i) }
    puzzle(THROUGH + 1, "ada", 10, "Ada L")
    daily(nil, "cy", 10, "Cy")

    assert_equal ["Ada L", "Bo", "Cy"], board("recent", "puzzle")[:rows].map { |r| r[:name] }
  end

  test "a viewer outside the top ten gets their own row, and no ids leave" do
    ids = (1..12).map { |n| "p#{n}" }
    5.times { |i| ids.each_with_index { |id, j| puzzle(THROUGH - i, id, 10 + j) } }

    seen = PerformanceBoard.for_viewer("p12", DailyPuzzle.closes_at(THROUGH))["recent"]["puzzle"]
    assert_equal 12, seen[:total]
    assert_equal [*(1..10), 12], seen[:rows].map { |r| r[:rank] }
    assert_equal [12], seen[:rows].select { |r| r[:mine] }.map { |r| r[:rank] }
    assert seen[:rows].none? { |r| r.key?(:group) }

    anon = PerformanceBoard.for_viewer(nil, DailyPuzzle.closes_at(THROUGH))["recent"]["puzzle"]
    assert_equal 10, anon[:rows].length
  end

  test "split ids that share a name count as one player, with their best finish each day" do
    5.times do |i|
      day = THROUGH - i
      puzzle(day, "rose-#{i}", 10, i.even? ? "Rose" : " rose ")
      puzzle(day, "bo", 20, "Bo")
      puzzle(day, "anon-#{i}", 30)
      puzzle(day, "cy", 40)
    end
    puzzle(THROUGH, "rose-again", 50, "ROSE")

    rows = board("recent", "puzzle")[:rows]
    assert_equal [["rose", 100.0, 5, 5], ["bo", 66.7, 5, 0], ["cy", 0.0, 5, 0]],
      rows.map { |r| [r[:group].sub(/rose.*/, "rose"), *r.values_at(:score, :days, :wins)] }
    assert_equal "rose", rows.first[:name].downcase
    assert_equal({ "puzzle" => 4 }, board("recent", "puzzle")[:needed]["anon-0"], "unnamed ids stay apart")

    seen = PerformanceBoard.for_viewer("rose-3", DailyPuzzle.closes_at(THROUGH))["recent"]["puzzle"]
    assert_equal [1], seen[:rows].select { |r| r[:mine] }.map { |r| r[:rank] }
  end

  test "ids tied to an account count together, and loose ids of the same name join them" do
    account = Account.create!(email: "rose@example.com", player_id: SecureRandom.uuid)
    other = Account.create!(email: "other@example.com", player_id: SecureRandom.uuid)
    PlayerMerge.create!(account: account, from_player_id: "merged", to_player_id: account.player_id)
    ids = [account.player_id, "merged", "loose-1", "loose-2", account.player_id]
    ids.each_with_index do |id, i|
      puzzle(THROUGH - i, id, 10, id == "merged" ? nil : "Rose")
      puzzle(THROUGH - i, other.player_id, 20, "Rose")
      puzzle(THROUGH - i, "bo", 30, "Bo")
    end

    rows = board("recent", "puzzle")[:rows]
    assert_equal [account.player_id, other.player_id, "bo"], rows.map { |r| r[:group] }, "two accounts stay apart"
    assert_equal 5, rows.first[:days]
  end

  private

  def board(window, mode)
    PerformanceBoard.new(THROUGH).compute[:boards][window][mode]
  end

  def field(kind, day)
    send(kind, day, "ada", 10, "Ada")
    send(kind, day, "bo", 20, "Bo")
    send(kind, day, "cy", 30)
  end

  def at(day)
    (day || THROUGH).in_time_zone(DailyPuzzle::TIME_ZONE) + 12.hours
  end

  def puzzle(day, player, secs, name = nil)
    PuzzleRun.create!(id: SecureRandom.uuid, player_id: player, puzzle_on: day, cards: [], display_name: name,
                      started_at: at(day) - 1.minute, completed_at: at(day), elapsed_ms: secs * 1000)
  end

  def daily(day, player, secs, name = nil)
    game = SoloGame.create!(id: SecureRandom.uuid, player_id: player, seed: "1", status: "completed",
                            started_at: at(day) - 1.minute, completed_at: at(day), daily_on: day)
    SoloScore.create!(solo_game: game, player_id: player, display_name: name, elapsed_ms: secs * 1000,
                      completed_at: at(day), daily_on: day, events: [])
  end
end
