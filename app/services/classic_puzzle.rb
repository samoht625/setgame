# frozen_string_literal: true

# The daily classic Set puzzle: 12 cards holding exactly 6 sets, find them all.
# Everyone gets the same board each day. Days roll over at midnight Pacific,
# like the Daily Deal, and are numbered from launch.
class ClassicPuzzle
  TIME_ZONE = DailyPuzzle::TIME_ZONE
  LAUNCH_DATE = Date.new(2026, 10, 25)
  CARD_COUNT = DailyPuzzle::CONFIG.fetch("puzzle_card_count")
  SET_COUNT = DailyPuzzle::CONFIG.fetch("puzzle_set_count")
  LEADERBOARD_SIZE = DailyPuzzle::LEADERBOARD_SIZE
  # Clock slack between the browser's timer (started once the cards paint)
  # and the server's start time.
  CLOCK_SLACK_MS = 10_000
  # Faster than anyone can find six sets: a scripted solve, kept off the leaderboard.
  MIN_ELAPSED_MS = 6_000
  # No one picks the cards of the next set faster than this.
  MIN_CLAIM_GAP_MS = 100
  # The run ends on its last find.
  ELAPSED_TOLERANCE_MS = 250

  attr_reader :date

  def self.today(now = Time.current)
    new(now.in_time_zone(TIME_ZONE).to_date)
  end

  def self.seed_key
    @seed_key ||= Rails.application.key_generator.generate_key("setgame classic puzzle seed", 32)
  end

  # Every set among the cards, each as its sorted card ids.
  def self.sets_in(cards)
    cards = cards.to_a
    found = []
    cards.combination(2) do |a, b|
      third = Rules.third_card(a, b)
      next unless third && third > a && third > b && cards.include?(third)

      found << [a, b, third].sort
    end
    found.uniq.sort
  end

  # Deterministic for a seed: deal 12 random cards until exactly 6 sets show.
  def self.generate(seed)
    rng = Random.new(seed)
    deck = (1..81).to_a
    100_000.times do
      board = deck.sample(CARD_COUNT, random: rng)
      return board if sets_in(board).length == SET_COUNT
    end
    raise "no #{SET_COUNT}-set board found for seed #{seed}"
  end

  def initialize(date)
    @date = date
  end

  def number
    [(date - LAUNCH_DATE).to_i + 1, 1].max
  end

  def next_at
    (date + 1).in_time_zone(TIME_ZONE)
  end

  # Once anyone has played, the stored board wins, so rotating the app secret
  # mid-day can't hand later players different cards.
  def cards
    @cards ||= PuzzleRun.where(puzzle_on: date).pick(:cards).presence || self.class.generate(derived_seed)
  end

  def sets
    @sets ||= self.class.sets_in(cards)
  end

  def set?(triple)
    sets.include?(Array(triple).map(&:to_i).sort)
  end

  def run_for(player_id)
    PuzzleRun.find_by(player_id: player_id, puzzle_on: date)
  end

  # The player's run for the day, started now if they haven't one yet.
  def start_run(player_id)
    run_for(player_id) || PuzzleRun.create!(
      id: SecureRandom.uuid,
      player_id: player_id,
      puzzle_on: date,
      cards: cards,
      started_at: Time.current
    )
  rescue ActiveRecord::RecordNotUnique
    run_for(player_id)
  end

  # Keeps the found sets that are real, new and in time order.
  def valid_claims(raw)
    seen = []
    last_t = -1
    Array(raw).first(SET_COUNT * 2).filter_map do |claim|
      claim = claim.to_unsafe_h if claim.respond_to?(:to_unsafe_h)
      next unless claim.is_a?(Hash)

      triple = Array(claim["cards"] || claim[:cards]).map { |c| Integer(c, exception: false) }
      t_ms = Integer(claim["t_ms"] || claim[:t_ms], exception: false)
      next unless triple.length == 3 && triple.all? && t_ms && t_ms >= last_t

      triple.sort!
      next if seen.include?(triple) || !set?(triple)

      seen << triple
      last_t = t_ms
      { "cards" => triple, "t_ms" => t_ms }
    end
  end

  def record_progress!(run, raw_claims)
    return if run.finished? || DailyPuzzle.closed?(date)

    claims = valid_claims(raw_claims)
    return unless claims.length > run.found.length

    PuzzleRun.where(id: run.id, completed_at: nil).update_all(claims: claims, updated_at: Time.current)
  end

  # Verifies a finished run: all six sets found, a time no shorter than the last
  # find (or than a person could manage) and no longer than the server has
  # seen the run open. A closed day takes no more runs: its leaderboard is
  # final and its solution is in the archive.
  def finish!(run, elapsed_ms:, claims:, misses:, display_name:, attempts: nil)
    return :already_finished if run.finished?
    return :day_closed if DailyPuzzle.closed?(date)

    claims = valid_claims(claims)
    return :incomplete unless claims.length == SET_COUNT

    elapsed = Integer(elapsed_ms, exception: false)
    return :invalid_time unless plausible_time?(run, elapsed, claims)

    misses = Integer(misses, exception: false).to_i.clamp(0, 9_999)
    # Hits and misses in order ("hmhh…"), kept only when it agrees with the run.
    attempts = attempts.to_s
    attempts = nil unless attempts.match?(/\A[hm]{0,60}\z/) && attempts.count("h") == SET_COUNT && attempts.count("m") == misses
    updated = DailyPuzzle.record_finish(date) do |now|
      PuzzleRun.where(id: run.id, completed_at: nil).update_all(
        claims: claims,
        elapsed_ms: elapsed,
        misses: misses,
        attempts: attempts,
        completed_at: now,
        display_name: PlayerName.sanitize(display_name) || run.display_name,
        updated_at: now
      )
    end
    return :day_closed unless updated
    return :already_finished unless updated == 1

    run.reload
    :ok
  end

  def leaderboard(limit: LEADERBOARD_SIZE)
    finished_runs.select(:id, :player_id, :display_name, :elapsed_ms, :completed_at, :misses)
      .order(:elapsed_ms, :completed_at).limit(limit)
  end

  def total
    finished_runs.count
  end

  def attempted?(player_id)
    PuzzleRun.exists?(player_id: player_id, puzzle_on: date)
  end

  def rank_of(run)
    DailyStanding.rank_of("puzzle", date, run)
  end

  def played_dates(player_id)
    PuzzleRun.finished.where(player_id: player_id).pluck(:puzzle_on)
  end

  def streak_for(player_id)
    DailyPuzzle.streak(played_dates(player_id), today: date)
  end

  private

  def plausible_time?(run, elapsed, claims)
    return false unless elapsed && elapsed >= MIN_ELAPSED_MS

    times = claims.map { |claim| claim["t_ms"] }
    return false unless elapsed.between?(times.last, times.last + ELAPSED_TOLERANCE_MS)
    return false if times.each_cons(2).any? { |a, b| b - a < MIN_CLAIM_GAP_MS }

    open_ms = ((Time.current - run.started_at) * 1000).to_i
    elapsed <= open_ms + CLOCK_SLACK_MS && open_ms - elapsed <= SoloReplay::Verifier::MAX_SUBMIT_DELAY_MS
  end

  def finished_runs
    PuzzleRun.finished.where(puzzle_on: date)
  end

  def derived_seed
    OpenSSL::HMAC.digest("SHA256", self.class.seed_key, "puzzle:#{date.iso8601}").unpack1("N")
  end
end
