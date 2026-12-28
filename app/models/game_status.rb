# frozen_string_literal: true

# Today's Puzzle or Daily Deal as one player sees it: the leaderboard and
# their own try. /api/puzzle and /api/daily serve it, and the page inlines it
# (see HomeController) so the first paint already shows the right card
# instead of a loading one.
class GameStatus
  def initialize(kind, game_class)
    @kind = kind
    @game_class = game_class
  end

  def for(player_id)
    game = @game_class.today
    yesterday = game.date - 1
    stats = DailyStanding.day_stats(@kind, [game.date, yesterday])
    distribution = stats.fetch(game.date, DailyStanding::EMPTY_DISTRIBUTION)
    total = distribution.count
    played = game.played_dates(player_id)
    streak = DailyPuzzle.streak(played, today: game.date)
    mine = DailyStanding.entry_for(@kind, game.date, player_id, puzzle: game)
    theirs = if played.include?(yesterday)
      summary = DailyStanding.day_summary(@kind, yesterday, distribution: stats.fetch(yesterday, DailyStanding::EMPTY_DISTRIBUTION))
      DailyStanding.for_player(@kind, yesterday, player_id, summary: summary, played_dates: played)
    end

    attempted = mine.present? || game.attempted?(player_id)
    resumable = attempted && mine.nil? && @kind == "daily" && game.resumable_game(player_id).present?
    summary(game).merge(
      total: total,
      stats: DailyStanding.serialize_distribution(distribution),
      leaderboard: game.leaderboard.map { |row| entry(row) },
      me: {
        attempted: attempted,
        streak: streak,
        result: mine && result(game, mine, total: total, streak: streak),
        yesterday: DailyStanding.serialize(theirs),
        **(resumable ? { resumable: true } : {})
      }
    )
  end

  # Whether the player is done with today's game: the Daily Deal once its try
  # is used, the Puzzle once it's finished.
  def done?(player_id)
    game = @game_class.today
    @kind == "daily" ? game.attempted?(player_id) : PuzzleRun.finished.exists?(player_id: player_id, puzzle_on: game.date)
  end

  def summary(game)
    { date: game.date.iso8601, number: game.number, next_at: game.next_at.iso8601 }
  end

  def entry(row)
    {
      player_id: row.player_id,
      display_name: row.display_name,
      elapsed_ms: row.elapsed_ms,
      misses: row.misses,
      completed_at: row.completed_at.iso8601,
      replay: @kind == "daily" && row.replay?
    }
  end

  def result(game, row, total: game.total, streak: game.streak_for(row.player_id))
    rank = game.rank_of(row)
    marks = DailyStanding.marks_for(@kind, row)
    {
      display_name: row.display_name,
      elapsed_ms: row.elapsed_ms,
      misses: row.misses,
      rank: rank,
      total: total,
      streak: streak,
      marks: marks,
      share_token: DailyShare.token(kind: @kind, number: game.number, elapsed_ms: row.elapsed_ms, rank: rank, total: total, streak: streak, marks: marks),
      replay: @kind == "daily" && row.claims.present?
    }
  end
end
