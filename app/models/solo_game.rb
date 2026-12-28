# frozen_string_literal: true

class SoloGame < ApplicationRecord
  self.primary_key = "id"

  RULES_VERSION = 1
  MAX_OPEN_PER_PLAYER = 5
  EXPIRES_AFTER = 7.days
  EXPIRE_STALE_INTERVAL = 5.minutes
  # 81 cards make at most 27 disjoint sets.
  MAX_SETS = 27

  @expire_stale_lock = Mutex.new
  @last_expire_stale_at = nil

  has_one :solo_score, dependent: :destroy

  validates :player_id, presence: true
  validates :seed, presence: true
  validates :status, inclusion: { in: %w[open completed expired] }

  scope :open_games, -> { where(status: "open") }

  def self.expire_stale!(force: false)
    now = Time.current
    should_run = @expire_stale_lock.synchronize do
      if force || @last_expire_stale_at.nil? || now < @last_expire_stale_at || (now - @last_expire_stale_at) >= EXPIRE_STALE_INTERVAL
        @last_expire_stale_at = now
        true
      else
        false
      end
    end
    return 0 unless should_run

    open_games.where("started_at < ?", EXPIRES_AFTER.ago).update_all(
      status: "expired",
      updated_at: now
    )
  rescue StandardError
    @expire_stale_lock.synchronize { @last_expire_stale_at = nil if @last_expire_stale_at == now }
    raise
  end

  def self.reset_expire_stale_throttle!
    @expire_stale_lock.synchronize { @last_expire_stale_at = nil }
  end

  # Starting a new game abandons the player's oldest open games so the open
  # count stays under MAX_OPEN_PER_PLAYER. Abandoned games (restarts, idle
  # resets, rejected submits) must never lock a player out of the leaderboard.
  # Ranked daily games are left alone: each is the player's only ranked
  # attempt that day and has its own one-per-day limit.
  def self.abandon_excess_open!(player_id:, keep:)
    excess_ids = open_games
      .where(player_id: player_id, daily_on: nil)
      .order(started_at: :desc)
      .offset(keep)
      .pluck(:id)
    return if excess_ids.empty?

    where(id: excess_ids).update_all(status: "expired", updated_at: Time.current)
  end

  def open?
    status == "open"
  end

  def expired?
    status == "expired" || (open? && started_at < EXPIRES_AFTER.ago)
  end

  # Client-reported progress of an unfinished game, kept for funnel analysis.
  # It only ever grows, and finished games keep their verified count.
  # Claims ({type, cards, t_ms since the deal}) ride along so unfinished games
  # keep which sets were found and when; gaps between sets are t_ms deltas.
  # Only claims that replay on the game's own deal are kept: they feed the
  # public /stats page.
  def self.record_progress!(id:, player_id:, sets_found:, events: nil)
    seed = where(id: id, player_id: player_id, started_at: EXPIRES_AFTER.ago..).where.not(status: "completed").pick(:seed)
    return 0 unless seed

    claims = replayable_claims(seed, sanitize_claims(events))
    sets = [Integer(sets_found, exception: false).to_i, claims.length].max.clamp(0, MAX_SETS)
    now = Time.current
    attrs = { sets_found: sets, progress_at: now, updated_at: now }
    attrs[:events] = claims if claims.any?
    where(id: id, player_id: player_id)
      .where.not(status: "completed")
      .where("sets_found < ?", sets)
      .update_all(attrs)
  end

  def self.sanitize_claims(events)
    list = events.respond_to?(:to_unsafe_h) ? events.to_unsafe_h.values : events
    Array(list).first(MAX_SETS).filter_map do |event|
      event = event.to_unsafe_h if event.respond_to?(:to_unsafe_h)
      next unless event.is_a?(Hash)
      cards = Array(event["cards"] || event[:cards]).map { |c| Integer(c, exception: false) }
      t_ms = Integer(event["t_ms"] || event[:t_ms], exception: false)
      next unless cards.length == 3 && cards.all? { |c| c&.between?(1, 81) } && t_ms && t_ms >= 0

      { "type" => "claim", "cards" => cards.sort, "t_ms" => t_ms }
    end
  end

  # The leading claims that are real, in-order finds on this seed's deal.
  def self.replayable_claims(seed, claims)
    sim = SoloReplay::Simulator.new(seed)
    last_t = 0
    claims.take_while do |claim|
      next false if sim.finished? || claim["t_ms"] < last_t

      sim.apply_claim!(claim["cards"])
      last_t = claim["t_ms"]
      true
    rescue RuntimeError
      false
    end
  end

  def mark_completed!(sets_found:)
    now = Time.current
    update!(status: "completed", completed_at: now, sets_found: sets_found, progress_at: now)
  end
end
