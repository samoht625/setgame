# frozen_string_literal: true

# Standings for one Pacific day of the Puzzle or Daily Deal, ranked across ALL
# finishers (both anonymous browsers and signed-in accounts).
module DailyStanding
  Summary = Data.define(:kind, :date, :number, :total, :median_ms, :best_ms)
  PlayerResult = Data.define(
    :kind, :date, :number, :elapsed_ms, :rank, :total,
    :percentile, :median_ms, :best_ms, :streak, :marks, :share_token
  ) do
    def game_name
      kind == "puzzle" ? "Puzzle" : "Daily Deal"
    end

    def rank_summary
      total > 1 ? "##{rank} of #{total}, top #{percentile}%" : "##{rank} of #{total}"
    end
  end

  module_function

  def format_time(ms)
    return "–" unless ms

    seconds = ms.to_i / 1000
    format("%d:%02d", seconds / 60, seconds % 60)
  end

  def percentile(rank, total)
    return 100 if total.to_i <= 0

    ((rank.to_f / total) * 100).ceil.clamp(1, 100)
  end

  def median(sorted_values)
    return nil if sorted_values.empty?

    mid = sorted_values.length / 2
    sorted_values.length.odd? ? sorted_values[mid] : (sorted_values[mid - 1] + sorted_values[mid]) / 2
  end

  # Aggregate stats across ALL players (including anonymous) for one day & mode.
  def day_summary(kind, date)
    kind = kind.to_s
    times = elapsed_times(kind, date)
    puzzle = puzzle_for(kind, date)
    Summary.new(
      kind: kind,
      date: date,
      number: puzzle.number,
      total: times.length,
      median_ms: median(times),
      best_ms: times.first
    )
  end

  # One player's standing for a day, ranked against ALL finishers.
  # Returns nil if the player did not finish that mode on that date.
  def for_player(kind, date, player_id, summary: nil)
    kind = kind.to_s
    puzzle = puzzle_for(kind, date)
    entry = if kind == "puzzle"
      run = puzzle.run_for(player_id)
      run if run&.finished?
    else
      puzzle.score_for(player_id)
    end
    return nil unless entry

    summary ||= day_summary(kind, date)
    return nil if summary.total.zero?

    rank = puzzle.rank_of(entry)
    streak = puzzle.streak_for(player_id)
    marks = kind == "puzzle" ? entry.marks : (entry.claims ? ShareGrid.daily_marks(entry.claims) : "")
    token = DailyShare.token(
      kind: kind,
      number: puzzle.number,
      elapsed_ms: entry.elapsed_ms,
      rank: rank,
      total: summary.total,
      streak: streak,
      marks: marks
    )
    PlayerResult.new(
      kind: kind,
      date: date,
      number: puzzle.number,
      elapsed_ms: entry.elapsed_ms,
      rank: rank,
      total: summary.total,
      percentile: percentile(rank, summary.total),
      median_ms: summary.median_ms,
      best_ms: summary.best_ms,
      streak: streak,
      marks: marks,
      share_token: token
    )
  end

  # Both daily games this player finished on `date` (Puzzle first, then Daily Deal).
  def results_for(player_id, date, summaries: {})
    %w[puzzle daily].filter_map do |kind|
      summary = summaries[kind] ||= day_summary(kind, date)
      for_player(kind, date, player_id, summary: summary)
    end
  end

  def serialize(result)
    return nil unless result

    {
      kind: result.kind,
      date: result.date.iso8601,
      number: result.number,
      elapsed_ms: result.elapsed_ms,
      rank: result.rank,
      total: result.total,
      percentile: result.percentile,
      median_ms: result.median_ms,
      best_ms: result.best_ms,
      streak: result.streak,
      marks: result.marks,
      share_token: result.share_token
    }
  end

  def elapsed_times(kind, date)
    if kind.to_s == "puzzle"
      PuzzleRun.finished.where(puzzle_on: date).order(:elapsed_ms).pluck(:elapsed_ms)
    else
      SoloScore.where(daily_on: date).order(:elapsed_ms).pluck(:elapsed_ms)
    end
  end

  def puzzle_for(kind, date)
    kind.to_s == "puzzle" ? ClassicPuzzle.new(date) : DailyPuzzle.new(date)
  end
end
