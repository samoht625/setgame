# frozen_string_literal: true

# One shared solo deal per day. Days roll over at midnight Pacific time and are
# numbered from launch: "Set Daily #1" is the first day anyone played one.
class DailyPuzzle
  CONFIG = JSON.parse(Rails.root.join("config/daily.json").read).freeze
  TIME_ZONE = CONFIG.fetch("time_zone")
  LEADERBOARD_SIZE = CONFIG.fetch("leaderboard_size")
  # A day closes this long after it ends at midnight Pacific: 12:15 AM. It is
  # the one cutoff for a day's results. A run started before midnight can be
  # finished until then; at that moment the standings are final, the results
  # email is written from them (Reminder) and the day opens in the archive
  # with its solution (DailyArchive). The number is in config/daily.json,
  # which the pages read too (lib/daily.ts).
  RESULTS_CUTOFF = CONFIG.fetch("results_cutoff_minutes").minutes

  attr_reader :date

  def self.today(now = Time.current)
    new(now.in_time_zone(TIME_ZONE).to_date)
  end

  # The latest day that is closed. Every "has this day ended?" question, for
  # both dailies, is answered here, by the same clock and zone as today.
  def self.last_closed_date(now = Time.current)
    today(now - RESULTS_CUTOFF).date - 1
  end

  def self.closed?(date, now = Time.current)
    date <= last_closed_date(now)
  end

  # The moment `date` closes: 12:15 AM Pacific on the day after.
  def self.closes_at(date)
    (date + 1).in_time_zone(TIME_ZONE) + RESULTS_CUTOFF
  end

  # Where a finished run is written, so that a closed day's standings never
  # change. The block gets the time to record the finish at; once `date` has
  # closed it isn't called and nil comes back. That time is read while
  # holding the database's write lock, so a finish that counts is committed
  # before anything that takes the lock after the cutoff (settle_finishes!).
  # `date` is nil for a game that belongs to no day.
  def self.record_finish(date)
    ApplicationRecord.transaction do
      hold_write_lock
      now = Time.current
      yield now unless date && closed?(date, now)
    end
  end

  # Waits for any finish still being written. Called at or after a day's
  # cutoff, it returns once every finish that counts for that day can be read.
  def self.settle_finishes!
    ApplicationRecord.transaction { hold_write_lock }
  end

  # SQLite has one write lock and a transaction takes it as it begins
  # (BEGIN IMMEDIATE), but Rails only begins one at its first statement.
  def self.hold_write_lock
    ApplicationRecord.connection.execute("SELECT 1")
  end
  private_class_method :hold_write_lock

  LAUNCH_DATE_KEY = "daily_launch_date"

  # The first day anyone played a Daily Deal (day #1); nil before then.
  # It is pinned in SiteSetting, so numbering survives the loss of that game.
  def self.launch_date
    return @launch_date if @launch_date

    pinned = SiteSetting.get(LAUNCH_DATE_KEY)
    date = pinned ? Date.iso8601(pinned) : SoloGame.where.not(daily_on: nil).minimum(:daily_on)
    @launch_date = date if date
  end

  def self.pin_launch_date(date)
    return if @launch_pinned

    @launch_date = Date.iso8601(SiteSetting.pin(LAUNCH_DATE_KEY, (launch_date || date).iso8601))
    @launch_pinned = true
  end

  def self.reset_launch_date!
    @launch_date = nil
    @launch_pinned = false
  end

  # Consecutive completed days ending today, or ending yesterday while today's
  # daily is still unplayed (the streak is alive until a day is missed).
  def self.streak(dates, today:)
    played = dates.to_set
    day = played.include?(today) ? today : today - 1
    count = 0
    while played.include?(day)
      count += 1
      day -= 1
    end
    count
  end

  def self.seed_key
    @seed_key ||= Rails.application.key_generator.generate_key("setgame daily seed", 32)
  end

  def initialize(date)
    @date = date
  end

  # Deterministic per date, but derived from the app's secret so tomorrow's
  # deal can't be computed from the public source code. Once someone has
  # played, the stored seed wins, so rotating the secret mid-day can't hand
  # later players a different deal.
  def seed
    @seed ||= SoloGame.where(daily_on: date).pick(:seed)&.to_i || derived_seed
  end

  def number
    @number ||= begin
      launch = self.class.launch_date || date
      (date - [launch, date].min).to_i + 1
    end
  end

  def next_at
    (date + 1).in_time_zone(TIME_ZONE)
  end

  def attempted?(player_id)
    SoloGame.exists?(player_id: player_id, daily_on: date)
  end

  # Returns the player's ranked game, or nil when today's attempt is used up.
  def start_ranked_game(player_id)
    return nil if attempted?(player_id)

    self.class.pin_launch_date(date)
    SoloGame.create!(
      id: SecureRandom.uuid,
      player_id: player_id,
      seed: seed.to_s,
      rules_version: SoloGame::RULES_VERSION,
      status: "open",
      started_at: Time.current,
      daily_on: date
    )
  rescue ActiveRecord::RecordNotUnique
    nil
  end

  # The player's unfinished try while its reported time can still be ranked.
  def resumable_game(player_id)
    game = SoloGame.open_games.find_by(player_id: player_id, daily_on: date)
    game if game && game.rules_version == SoloGame::RULES_VERSION &&
      game.started_at > (SoloReplay::Verifier::MAX_ELAPSED_MS / 1000).seconds.ago
  end

  def leaderboard(limit: LEADERBOARD_SIZE)
    SoloScore.daily_leaderboard(date: date, limit: limit)
  end

  def total
    SoloScore.where(daily_on: date).count
  end

  def score_for(player_id)
    SoloScore.find_by(player_id: player_id, daily_on: date)
  end

  def rank_of(score)
    DailyStanding.rank_of("daily", date, score)
  end

  def played_dates(player_id)
    SoloScore.where(player_id: player_id).where.not(daily_on: nil).pluck(:daily_on)
  end

  def streak_for(player_id)
    self.class.streak(played_dates(player_id), today: date)
  end

  private

  def derived_seed
    OpenSSL::HMAC.digest("SHA256", self.class.seed_key, "daily:#{date.iso8601}").unpack1("N")
  end
end
