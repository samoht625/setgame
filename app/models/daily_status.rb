# frozen_string_literal: true

# Today's Daily Deal as one player sees it: the leaderboard and their own
# try. /api/daily serves it, and the page inlines it (see HomeController) so
# the first paint already shows the right card instead of a loading one.
module DailyStatus
  module_function

  def for(player_id)
    puzzle = DailyPuzzle.today
    score = puzzle.score_for(player_id)
    distribution = DailyStanding.day_distribution("daily", puzzle.date)
    total = distribution.count
    streak = puzzle.streak_for(player_id)
    yesterday = DailyStanding.serialize(DailyStanding.for_player("daily", puzzle.date - 1.day, player_id))
    summary(puzzle).merge(
      total: total,
      stats: DailyStanding.serialize_distribution(distribution),
      leaderboard: puzzle.leaderboard.map { |entry_score| entry(entry_score) },
      me: {
        attempted: score.present? || puzzle.attempted?(player_id),
        streak: streak,
        result: score && result(puzzle, score, total: total, streak: streak),
        yesterday: yesterday
      }
    )
  end

  def summary(puzzle)
    { date: puzzle.date.iso8601, number: puzzle.number, next_at: puzzle.next_at.iso8601 }
  end

  def entry(score)
    {
      player_id: score.player_id,
      display_name: score.display_name,
      elapsed_ms: score.elapsed_ms,
      misses: score.misses,
      completed_at: score.completed_at.iso8601,
      replay: score.replay?
    }
  end

  def result(puzzle, score, total: puzzle.total, streak: puzzle.streak_for(score.player_id))
    rank = puzzle.rank_of(score)
    claims = score.claims
    marks = claims ? ShareGrid.daily_marks(claims) : ""
    {
      display_name: score.display_name,
      elapsed_ms: score.elapsed_ms,
      misses: score.misses,
      rank: rank,
      total: total,
      streak: streak,
      marks: marks,
      share_token: DailyShare.token(number: puzzle.number, elapsed_ms: score.elapsed_ms, rank: rank, total: total, streak: streak, marks: marks),
      replay: claims.present?
    }
  end
end
