# frozen_string_literal: true

# Standings for one Pacific day of the Puzzle or Daily Deal, ranked across ALL
# finishers (both anonymous browsers and signed-in accounts).
module DailyStanding
  # Small-sample thresholds for showing time distribution alongside the best time:
  # 1-2 finishers show best only; 3+ add the median; 4+ add Q1-Q3 (middle half).
  MIN_MEDIAN_COUNT = 3
  MIN_QUARTILE_COUNT = 4

  Distribution = Data.define(:count, :best_ms, :p25_ms, :median_ms, :p75_ms) do
    def show_median?
      count >= MIN_MEDIAN_COUNT && !median_ms.nil?
    end

    def show_quartiles?
      count >= MIN_QUARTILE_COUNT && !p25_ms.nil? && !p75_ms.nil?
    end
  end

  EMPTY_DISTRIBUTION = Distribution.new(count: 0, best_ms: nil, p25_ms: nil, median_ms: nil, p75_ms: nil)

  Summary = Data.define(:kind, :date, :number, :total, :median_ms, :best_ms, :p25_ms, :p75_ms)
  PlayerResult = Data.define(
    :kind, :date, :number, :elapsed_ms, :rank, :total,
    :percentile, :median_ms, :best_ms, :p25_ms, :p75_ms, :streak, :marks, :share_token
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

  # Per-day finisher count, best, median and Q1-Q3 times across one or many dates
  # in a single SQL query backed by the (date, elapsed_ms) covering index.
  def day_stats(kind, dates, as_of: nil)
    date_list = Array(dates).map(&:to_date).uniq
    return {} if date_list.empty?

    puzzle = kind.to_s == "puzzle"
    table = puzzle ? "puzzle_runs" : "solo_scores"
    date_col = puzzle ? "puzzle_on" : "daily_on"
    where_sql = if puzzle
      "completed_at IS NOT NULL AND elapsed_ms IS NOT NULL AND #{date_col} IN (?)"
    else
      "#{date_col} IN (?)"
    end
    binds = [date_list]
    if as_of
      where_sql = "#{where_sql} AND completed_at <= ?"
      binds << as_of
    end

    sql = ApplicationRecord.sanitize_sql_array([<<~SQL, *binds])
      WITH ranked AS (
        SELECT
          #{date_col} AS day_on,
          elapsed_ms,
          ROW_NUMBER() OVER w AS rn,
          COUNT(*) OVER (
            PARTITION BY #{date_col}
            ORDER BY elapsed_ms
            ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING
          ) AS n
        FROM #{table}
        WHERE #{where_sql}
        WINDOW w AS (PARTITION BY #{date_col} ORDER BY elapsed_ms)
      )
      SELECT
        day_on,
        MAX(n) AS cnt,
        MIN(elapsed_ms) AS best_ms,
        MAX(CASE WHEN rn = (n - 1) / 2 + 1 THEN elapsed_ms END) AS p50_lo,
        MAX(CASE WHEN rn = n / 2 + 1 THEN elapsed_ms END) AS p50_hi,
        MAX(CASE WHEN rn = (n - 1) / 4 + 1 THEN elapsed_ms END) AS p25_lo,
        MAX(CASE WHEN rn = (n + 2) / 4 + 1 THEN elapsed_ms END) AS p25_hi,
        MAX(CASE WHEN rn = (3 * (n - 1)) / 4 + 1 THEN elapsed_ms END) AS p75_lo,
        MAX(CASE WHEN rn = (3 * (n - 1) + 3) / 4 + 1 THEN elapsed_ms END) AS p75_hi
      FROM ranked
      GROUP BY day_on
    SQL

    ApplicationRecord.connection.select_rows(sql).each_with_object({}) do |(day_on, cnt, best_ms, p50_lo, p50_hi, p25_lo, p25_hi, p75_lo, p75_hi), out|
      n = cnt.to_i
      quartiles = n >= MIN_QUARTILE_COUNT
      out[day_on.to_date] = Distribution.new(
        count: n,
        best_ms: best_ms.to_i,
        p25_ms: quartiles ? interpolate_quarter(p25_lo.to_i, p25_hi.to_i, (n - 1) % 4) : nil,
        median_ms: (p50_lo.to_i + p50_hi.to_i) / 2,
        p75_ms: quartiles ? interpolate_quarter(p75_lo.to_i, p75_hi.to_i, (3 * (n - 1)) % 4) : nil
      )
    end
  end

  def day_distribution(kind, date, as_of: nil)
    date = date.to_date
    day_stats(kind, [date], as_of: as_of).fetch(date, EMPTY_DISTRIBUTION)
  end

  def serialize_distribution(distribution)
    return nil unless distribution&.show_median?

    {
      best_ms: distribution.best_ms,
      median_ms: distribution.median_ms,
      p25_ms: distribution.p25_ms,
      p75_ms: distribution.p75_ms
    }
  end

  def interpolate_quarter(lo, hi, rem)
    ((4 - rem) * lo + rem * hi + 2) / 4
  end

  # Aggregate stats across ALL players (including anonymous) for one day & mode.
  # When `as_of` is given, only runs completed at or before `as_of` are counted.
  # The results email passes the day's cutoff (DailyPuzzle.closes_at). Nothing
  # finishes on a day after that, so it only matters for days from before
  # the cutoff was 12:15 AM, when a run could finish until 2:00 AM.
  def day_summary(kind, date, as_of: nil)
    kind = kind.to_s
    dist = day_distribution(kind, date, as_of: as_of)
    puzzle = puzzle_for(kind, date)
    Summary.new(
      kind: kind,
      date: date,
      number: puzzle.number,
      total: dist.count,
      median_ms: dist.median_ms,
      best_ms: dist.best_ms,
      p25_ms: dist.p25_ms,
      p75_ms: dist.p75_ms
    )
  end

  # One player's standing for a day, ranked against ALL finishers.
  # Returns nil if the player did not finish that mode on that date (or after `as_of`).
  def for_player(kind, date, player_id, summary: nil, as_of: nil)
    kind = kind.to_s
    puzzle = puzzle_for(kind, date)
    entry = if kind == "puzzle"
      run = puzzle.run_for(player_id)
      run if run&.finished?
    else
      puzzle.score_for(player_id)
    end
    return nil unless entry
    return nil if as_of && entry.completed_at > as_of

    summary ||= day_summary(kind, date, as_of: as_of)
    return nil if summary.total.zero?

    rank = rank_of(kind, date, entry, as_of: as_of)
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
      p25_ms: summary.p25_ms,
      p75_ms: summary.p75_ms,
      streak: streak,
      marks: marks,
      share_token: token
    )
  end

  # Both daily games this player finished on `date` (Puzzle first, then Daily Deal).
  def results_for(player_id, date, summaries: {}, as_of: nil)
    %w[puzzle daily].filter_map do |kind|
      summary = summaries[kind] ||= day_summary(kind, date, as_of: as_of)
      for_player(kind, date, player_id, summary: summary, as_of: as_of)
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
      p25_ms: result.p25_ms,
      p75_ms: result.p75_ms,
      streak: result.streak,
      marks: result.marks,
      share_token: result.share_token
    }
  end

  def elapsed_times(kind, date, as_of: nil)
    finished_scope(kind, date, as_of: as_of).order(:elapsed_ms).pluck(:elapsed_ms)
  end

  def rank_of(kind, date, entry, as_of: nil)
    finished_scope(kind, date, as_of: as_of)
      .where("elapsed_ms < ? OR (elapsed_ms = ? AND completed_at < ?)", entry.elapsed_ms, entry.elapsed_ms, entry.completed_at)
      .count + 1
  end

  def finished_scope(kind, date, as_of: nil)
    scope = if kind.to_s == "puzzle"
      PuzzleRun.finished.where(puzzle_on: date)
    else
      SoloScore.where(daily_on: date)
    end
    as_of ? scope.where("completed_at <= ?", as_of) : scope
  end

  def puzzle_for(kind, date)
    kind.to_s == "puzzle" ? ClassicPuzzle.new(date) : DailyPuzzle.new(date)
  end
end
