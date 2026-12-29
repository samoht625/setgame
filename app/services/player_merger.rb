# frozen_string_literal: true

# Folds an anonymous player's history into an account's player.
#
# Practice games and scores simply move over. The Daily Deal and the Puzzle
# allow one ranked try per person per day, so where both players have a run
# on the same day the account's own run is kept, unless only the anonymous
# one was finished.
# The other run is deleted (it was a second look at the same deal), so the
# leaderboard never shows the same person twice for a day. Streaks, personal
# bests and stats are computed from the rows, so they follow automatically.
# The account keeps its own settings; it takes the anonymous player's only
# when it has none. The merged-away id is retired (PlayerResolver.anonymous?).
module PlayerMerger
  def self.any_games?(player_id)
    SoloGame.exists?(player_id: player_id) || PuzzleRun.exists?(player_id: player_id)
  end

  def self.merge!(from:, account:)
    to = account.player_id
    return if from.blank? || from == to

    dropped = { "daily" => [], "puzzle" => [] }
    ApplicationRecord.transaction do
      games = SoloGame.where(player_id: from).where.not(daily_on: nil).includes(:solo_score).to_a
      if games.any?
        own = SoloGame.where(player_id: to, daily_on: games.map(&:daily_on)).includes(:solo_score).index_by(&:daily_on)
        games.each do |game|
          mine = own[game.daily_on] or next
          loser = game.solo_score && !mine.solo_score ? mine : game
          dropped["daily"] << { "date" => loser.daily_on.iso8601, "game_id" => loser.id, "elapsed_ms" => loser.solo_score&.elapsed_ms }
          loser.destroy!
        end
      end

      runs = PuzzleRun.where(player_id: from).to_a
      if runs.any?
        own = PuzzleRun.where(player_id: to, puzzle_on: runs.map(&:puzzle_on)).index_by(&:puzzle_on)
        runs.each do |run|
          mine = own[run.puzzle_on] or next
          loser = run.finished? && !mine.finished? ? mine : run
          dropped["puzzle"] << { "date" => loser.puzzle_on.iso8601, "run_id" => loser.id, "elapsed_ms" => loser.elapsed_ms }
          loser.destroy!
        end
      end

      now = Time.current
      SoloGame.where(player_id: from).update_all(player_id: to, updated_at: now)
      SoloScore.where(player_id: from).update_all(player_id: to, updated_at: now)
      PuzzleRun.where(player_id: from).update_all(player_id: to, updated_at: now)
      Feedback.where(player_id: from).update_all(player_id: to, updated_at: now)
      DeviceToken.where(player_id: from).update_all(player_id: to, account_id: account.id, updated_at: now)
      if PlayerSetting.exists?(player_id: to)
        PlayerSetting.where(player_id: from).delete_all
      else
        PlayerSetting.where(player_id: from).update_all(player_id: to, updated_at: now)
      end
      PlayerSetting.bump_cache_version!
      move_source(from, to)
      move_capture_events(from, to)
      PlayerMerge.create!(account: account, from_player_id: from, to_player_id: to, dropped: dropped, created_at: now)
    end
    dropped
  end

  # The earlier first touch is the person's.
  def self.move_source(from, to)
    source = PlayerSource.find_by(player_id: from) or return
    mine = PlayerSource.find_by(player_id: to)
    if mine && mine.created_at <= source.created_at
      source.delete
    else
      mine&.delete
      source.update_columns(player_id: to)
    end
  end

  def self.move_capture_events(from, to)
    events = EmailCaptureEvent.where(player_id: from).to_a
    return if events.empty?

    key = ->(event) { [event.day_on, event.kind, event.event_type] }
    taken = EmailCaptureEvent.where(player_id: to).to_set(&key)
    duplicates, moving = events.partition { |event| taken.include?(key.(event)) }
    EmailCaptureEvent.where(id: duplicates.map(&:id)).delete_all if duplicates.any?
    EmailCaptureEvent.where(id: moving.map(&:id)).update_all(player_id: to) if moving.any?
  end
end
