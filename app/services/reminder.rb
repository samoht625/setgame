# frozen_string_literal: true

# Daily 12:15 AM Pacific results & missed-day nudge emails.
#
# Schedule: 12:15 AM Pacific (America/Los_Angeles), the moment yesterday
# closes (DailyPuzzle.closes_at). Nothing is ranked on a day after that, so
# the standings the email is written from are final, and they are the ones
# on the day's archive page, which opens at the same moment:
#   - Played yesterday (Puzzle and/or Daily Deal): send a results email with
#     final rank & percentile across ALL players (including anonymous), time vs
#     median & best, streak, and a "Play today's puzzle" button.
#   - Missed yesterday after playing the day before (1 missed day): send one
#     "you missed yesterday" nudge (`nudge_1`).
#   - Still hasn't played a week later (7 days after `nudge_1`, i.e. 8 missed
#     days): send one final nudge (`nudge_2`).
#   - Anything else (never played, days between nudges, or past `nudge_2`):
#     send nothing until they play again.
#
# Guardrails:
#   - At most one email per account per Pacific day (enforced by unique indexes
#     on reminder_deliveries).
#   - Never send a results email when the player did not finish a daily game
#     yesterday.
#   - Catch-up window (CATCH_UP) handles delayed runs or retries on transient
#     Resend errors, while never sending late in the day.
module Reminder
  # Kept for legacy Account validation compatibility.
  TIMES = (0...48).map { |i| i * 30 }.freeze
  DEFAULT_MINUTES = 480
  CATCH_UP = 3.hours
  # Resend allows a few requests a second; stay well under it.
  SEND_INTERVAL = 0.6
  # Days missed after last_played_on for each nudge:
  # - day after a missed day: played D, missed D+1 -> nudge_1 at 12:15 AM PT on D+2 (missed_days == 1)
  # - one week later: nudge_2 at 12:15 AM PT on D+9 (7 days after nudge_1, missed_days == 8)
  FIRST_NUDGE_MISSED_DAYS = 1
  SECOND_NUDGE_MISSED_DAYS = 8

  Plan = Struct.new(:account, :deal_on, :result_on, :email_type, :results, :preferred_game, keyword_init: true)

  def self.valid_minutes(value)
    minutes = Integer(value, exception: false)
    minutes if minutes && TIMES.include?(minutes)
  end

  # The account's scheduled email for `now`, or nil when nothing is due.
  def self.due(account, now: Time.current, summaries: {})
    return nil unless account.reminder_enabled?

    pt = now.in_time_zone(DailyPuzzle::TIME_ZONE)
    deal_on = pt.to_date
    result_on = deal_on - 1.day
    send_at = DailyPuzzle.closes_at(result_on)
    return nil unless pt >= send_at && pt < send_at + CATCH_UP
    # Turned on after today's 12:15 AM PT send: first eligible send is tomorrow at 12:15 AM PT.
    return nil if account.reminder_on_since && account.reminder_on_since > send_at

    existing = account.reminder_deliveries.where(deal_on: deal_on).or(account.reminder_deliveries.where(local_on: deal_on))
    return nil if existing.where.not(id: existing.retryable.select(:id)).exists?

    results = DailyStanding.results_for(account.player_id, result_on, summaries: summaries, as_of: send_at)
    if results.any?
      return Plan.new(
        account: account,
        deal_on: deal_on,
        result_on: result_on,
        email_type: "results",
        results: results,
        preferred_game: results.first.kind
      )
    end

    last_played = last_played_on(account.player_id, before: deal_on)
    return nil unless last_played

    missed_days = (result_on - last_played).to_i
    if missed_days == FIRST_NUDGE_MISSED_DAYS && !nudge_sent?(account, "nudge_1", after: last_played)
      Plan.new(
        account: account,
        deal_on: deal_on,
        result_on: result_on,
        email_type: "nudge_1",
        results: [],
        preferred_game: preferred_game(account.player_id)
      )
    elsif missed_days == SECOND_NUDGE_MISSED_DAYS && !nudge_sent?(account, "nudge_2", after: last_played)
      Plan.new(
        account: account,
        deal_on: deal_on,
        result_on: result_on,
        email_type: "nudge_2",
        results: [],
        preferred_game: preferred_game(account.player_id)
      )
    end
  end

  # Latest Pacific day strictly before `before` on which this player finished
  # either a Puzzle or a Daily Deal.
  def self.last_played_on(player_id, before:)
    [
      PuzzleRun.finished.where(player_id: player_id).where("puzzle_on < ?", before).maximum(:puzzle_on),
      SoloScore.where(player_id: player_id).where("daily_on < ?", before).maximum(:daily_on)
    ].compact.max
  end

  def self.nudge_sent?(account, email_type, after:)
    account.reminder_deliveries.where(email_type: email_type, status: "sent").where("deal_on > ?", after).exists?
  end

  # The mode this player finishes more (Puzzle wins on a tie since it is the front door).
  def self.preferred_game(player_id)
    puzzle_count = PuzzleRun.finished.where(player_id: player_id).count
    daily_count = SoloScore.where(player_id: player_id).where.not(daily_on: nil).count
    daily_count > puzzle_count ? "daily" : "puzzle"
  end

  # Sends every due 12:15 AM PT results / nudge email. Safe to run repeatedly or
  # from overlapping processes: each day is claimed atomically before sending.
  def self.run!(now: Time.current, logger: Rails.logger, pause: SEND_INTERVAL)
    counts = Hash.new(0)
    send_at = DailyPuzzle.closes_at(DailyPuzzle.today(now).date - 1)
    return counts unless now >= send_at && now < send_at + CATCH_UP
    raise "RESEND_API_KEY is not set" if Rails.env.production? && ResendMail.api_key.nil?

    summaries = {}
    # A finish accepted just before the cutoff may still be on its way into the database.
    DailyPuzzle.settle_finishes!
    deal_on = DailyPuzzle.today(now).date
    todays = ReminderDelivery.where(deal_on: deal_on).or(ReminderDelivery.where(local_on: deal_on))
    handled = todays.where.not(id: todays.retryable.select(:id)).select(:account_id)
    Account.with_reminder.where.not(id: handled).find_each do |account|
      plan = due(account, now: now, summaries: summaries)
      next unless plan

      outcome = deliver(plan, logger: logger)
      counts[outcome] += 1
      sleep(pause) if outcome == :sent && pause.positive?
    rescue StandardError => e
      counts[:failed] += 1
      logger.error("[Reminder] account=#{account.id} #{e.class}: #{e.message}")
    end
    counts
  end

  # Claims the day, then sends or skips. Returns :sent, :skipped, :failed or :taken.
  def self.deliver(plan, logger: Rails.logger)
    if plan.email_type == "results" && Array(plan.results).empty?
      logger.warn("[Reminder] refused results email with no played results account=#{plan.account.id} deal=#{plan.deal_on}")
      return :skipped
    end

    delivery = claim(plan)
    return :taken unless delivery

    kinds = plan.results.any? ? plan.results.map(&:kind).join(",") : plan.preferred_game.to_s
    result = begin
      ReminderMailer.deliver(plan, idempotency_key: "setgame-reminder-#{delivery.id}-#{plan.deal_on.iso8601}")
    rescue StandardError => e
      ResendMail::Result.new(ok: false, error: "#{e.class}: #{e.message}")
    end
    if result.ok?
      delivery.update!(status: "sent", email_type: plan.email_type, kinds: kinds, resend_id: result.id, error: nil)
      logger.info("[Reminder] sent account=#{plan.account.id} deal=#{plan.deal_on} type=#{plan.email_type} kinds=#{kinds} resend_id=#{result.id}")
      :sent
    else
      delivery.update!(status: "failed", email_type: plan.email_type, kinds: kinds, error: result.error.to_s.first(300))
      logger.warn("[Reminder] failed account=#{plan.account.id} deal=#{plan.deal_on} type=#{plan.email_type} attempt=#{delivery.attempts}: #{result.error.to_s.first(200)}")
      :failed
    end
  end

  # A one-off send outside the schedule (testing): records nothing, so the
  # scheduled run still happens normally. Returns ResendMail::Result.
  def self.send_test!(account, now: Time.current, logger: Rails.logger, email_type: "results")
    deal_on = DailyPuzzle.today(now).date
    result_on = deal_on - 1.day
    results = if email_type == "results"
      DailyStanding.results_for(account.player_id, result_on).presence || [sample_result(result_on)]
    else
      []
    end
    plan = Plan.new(
      account: account,
      deal_on: deal_on,
      result_on: result_on,
      email_type: email_type,
      results: results,
      preferred_game: results.first&.kind || preferred_game(account.player_id)
    )
    result = ReminderMailer.deliver(plan)
    logger.info("[Reminder] test send account=#{account.id} deal=#{deal_on} type=#{email_type} ok=#{result.ok?} resend_id=#{result.id}")
    result
  end

  def self.sample_result(date)
    puzzle = ClassicPuzzle.new(date)
    DailyStanding::PlayerResult.new(
      kind: "puzzle",
      date: date,
      number: puzzle.number,
      elapsed_ms: 48_000,
      rank: 42,
      total: 310,
      percentile: 14,
      median_ms: 72_000,
      best_ms: 19_000,
      p25_ms: 48_000,
      p75_ms: 105_000,
      streak: 5,
      marks: "hhhhhh",
      share_token: DailyShare.token(kind: "puzzle", number: puzzle.number, elapsed_ms: 48_000, rank: 42, total: 310, streak: 5, marks: "hhhhhh")
    )
  end

  # The day's row, newly made or a failed one retried, marked sending. Nil
  # when another run already has it.
  def self.claim(plan)
    ReminderDelivery.create!(
      account: plan.account,
      local_on: plan.deal_on,
      deal_on: plan.deal_on,
      email_type: plan.email_type,
      status: "sending",
      attempts: 1
    )
  rescue ActiveRecord::RecordNotUnique
    retried = ReminderDelivery.where(account: plan.account, deal_on: plan.deal_on).retryable
      .update_all(["status = 'sending', email_type = ?, attempts = attempts + 1, updated_at = ?", plan.email_type, Time.current])
    retried == 1 ? ReminderDelivery.find_by!(account: plan.account, deal_on: plan.deal_on) : nil
  end

  # Next 12:15 AM Pacific after max(account.reminder_on_since, now).
  def self.next_at(account, now: Time.current)
    since = [account.reminder_on_since, now].compact.max.in_time_zone(DailyPuzzle::TIME_ZONE)
    target = DailyPuzzle.closes_at(since.to_date - 1)
    target >= since ? target : DailyPuzzle.closes_at(since.to_date)
  end

  # Signed links. Play signs one browser in, once, until the day ends. Its
  # expiry is fixed so a retried email is the same email. Unsubscribe never
  # expires; turning email back on takes a short-lived token of its own.
  RESUBSCRIBE_LIFETIME = 1.hour

  def self.play_token(account, deal_on)
    verifier(:play).generate([account.id, deal_on.iso8601], expires_at: (deal_on + 1).in_time_zone(DailyPuzzle::TIME_ZONE))
  end

  def self.unsubscribe_token(account)
    verifier(:unsubscribe).generate(account.id)
  end

  def self.resubscribe_token(account)
    verifier(:resubscribe).generate(account.id, expires_in: RESUBSCRIBE_LIFETIME)
  end

  def self.account_for(purpose, token)
    payload = verifier(purpose).verified(token.to_s)
    id = purpose == :play ? Array(payload).first : payload
    id && Account.find_by(id: id)
  rescue ActiveSupport::MessageVerifier::InvalidSignature, ArgumentError
    nil
  end

  # The account a still unused Play link names.
  def self.play_account(token)
    account, day = play_link(token)
    account if account && (account.play_link_used_on.nil? || account.play_link_used_on < day)
  end

  # Spends a Play link and returns its account, or nil when it was already spent.
  def self.redeem_play(token)
    account, day = play_link(token)
    return unless account

    spent = Account.where(id: account.id).where("play_link_used_on IS NULL OR play_link_used_on < ?", day)
      .update_all(play_link_used_on: day)
    account if spent == 1
  end

  def self.play_link(token)
    account = account_for(:play, token) or return
    [account, Date.iso8601(Array(verifier(:play).verified(token.to_s)).second.to_s)]
  rescue Date::Error
    nil
  end

  def self.verifier(purpose)
    Rails.application.message_verifier("setgame reminder #{purpose}")
  end
end
