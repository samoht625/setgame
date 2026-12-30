# frozen_string_literal: true

# Deletes an account and everything stored about it: its email, sessions,
# sign-in links, reminders, push devices, settings, feedback and every game
# and score of its player, including players merged into it.
module AccountDeletion
  def self.call(account)
    ApplicationRecord.transaction do
      players = [ account.player_id, *account.player_merges.pluck(:from_player_id) ].uniq
      DailyPuzzle.pin_launch_date(DailyPuzzle.launch_date) if DailyPuzzle.launch_date

      puzzles = PuzzleRun.where(player_id: players).pluck(:puzzle_on, :cards).to_h
      deals = SoloGame.where(player_id: players).where.not(daily_on: nil).pluck(:daily_on, :seed).to_h

      SoloScore.where(player_id: players).delete_all
      SoloGame.where(player_id: players).delete_all
      PuzzleRun.where(player_id: players).delete_all
      keep_days(puzzles, deals)

      PlayerSetting.where(player_id: players).delete_all
      PlayerSource.where(player_id: players).delete_all
      Feedback.where(player_id: players).delete_all
      DeviceToken.where(player_id: players).or(DeviceToken.where(account_id: account.id)).delete_all
      EmailCaptureEvent.where(player_id: players).or(EmailCaptureEvent.where(account_id: account.id)).delete_all
      SignInToken.where(email: account.email).or(SignInToken.where(player_id: players)).delete_all
      account.destroy!
    end
    PlayerSetting.bump_cache_version!
  end

  # A day's board is read back from its stored games. When the last of them
  # goes and the board would otherwise change, an empty game of no one's
  # keeps it.
  def self.keep_days(puzzles, deals)
    puzzles.each do |date, cards|
      next if cards.blank? || ClassicPuzzle.new(date).cards == cards

      PuzzleRun.create!(id: SecureRandom.uuid, player_id: SecureRandom.uuid, puzzle_on: date, cards: cards,
                        started_at: date.in_time_zone(DailyPuzzle::TIME_ZONE))
    end
    deals.each do |date, seed|
      next if DailyPuzzle.new(date).seed == seed.to_i

      SoloGame.create!(id: SecureRandom.uuid, player_id: SecureRandom.uuid, seed: seed, status: "expired",
                       rules_version: SoloGame::RULES_VERSION, daily_on: date,
                       started_at: date.in_time_zone(DailyPuzzle::TIME_ZONE))
    end
  end
  private_class_method :keep_days
end
