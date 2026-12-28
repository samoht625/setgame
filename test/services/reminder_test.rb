# frozen_string_literal: true

require "test_helper"
require "minitest/mock"

class ReminderTest < ActiveSupport::TestCase
  # 12:15 AM Pacific on Nov 10, 2026 (PST = UTC-8, so 08:15 UTC).
  SEND_AT_PT = Time.utc(2026, 11, 10, 8, 15)
  YESTERDAY = Date.new(2026, 11, 9)
  TODAY = Date.new(2026, 11, 10)

  setup do
    ResendMail.deliveries.clear
    @account = travel_to(SEND_AT_PT - 30.days) do
      Account.create!(email: "rose@example.com", player_id: SecureRandom.uuid, time_zone: "America/Los_Angeles",
                      reminder_enabled: true, reminder_minutes: 480)
    end
  end

  test "sends 12:15 AM PT results email with rank, percentile, median, best, streak, play button, and one-click unsubscribe" do
    # 3 anonymous players + @account (2nd fastest of 4 => top 50%).
    finish_puzzle(YESTERDAY, player_id: SecureRandom.uuid, elapsed_ms: 19_000)
    finish_puzzle(YESTERDAY - 1.day, player_id: @account.player_id, elapsed_ms: 55_000)
    finish_puzzle(YESTERDAY, player_id: @account.player_id, elapsed_ms: 48_000)
    finish_puzzle(YESTERDAY, player_id: SecureRandom.uuid, elapsed_ms: 72_000)
    finish_puzzle(YESTERDAY, player_id: SecureRandom.uuid, elapsed_ms: 90_000)

    counts = Reminder.run!(now: SEND_AT_PT, pause: 0)
    assert_equal({ sent: 1 }, counts.to_h.symbolize_keys)

    mail = ResendMail.deliveries.sole
    assert_includes mail[:subject], "#2 of 4, top 50%"
    assert_includes mail[:html], "#2 of 4"
    assert_includes mail[:html], "Top 50%"
    assert_includes mail[:html], "0:48"   # player's time
    assert_includes mail[:html], "1:00"   # median of [19s, 48s, 72s, 90s] = 60s
    assert_includes mail[:html], "0:19"   # best
    assert_includes mail[:html], "2-day streak"
    assert_includes mail[:html], "Play today’s puzzle"
    assert_match %r{/play\?}, mail[:html]
    assert_match %r{to=puzzle}, mail[:text]

    assert_match %r{\A<https://setdaily\.app/reminders/unsubscribe\?t=.+>\z}, mail[:headers]["List-Unsubscribe"]
    assert_equal "List-Unsubscribe=One-Click", mail[:headers]["List-Unsubscribe-Post"]
    unsubscribe = mail[:headers]["List-Unsubscribe"][1..-2]
    assert_includes mail[:html], ERB::Util.html_escape(unsubscribe)
    assert_includes mail[:text], unsubscribe

    delivery = ReminderDelivery.sole
    assert_equal ["sent", "results", TODAY, TODAY, "puzzle"],
                 [delivery.status, delivery.email_type, delivery.deal_on, delivery.local_on, delivery.kinds]
  end

  # No run is recorded on a day after 12:15 AM PT any more (DailyPuzzle.record_finish). One from
  # before that rule, when a run could finish until 2:00 AM, is still left out of the email.
  test "standings reflect finishers as of 12:15 AM PT, including 12:00-12:15 AM finishers and excluding post-12:15 AM finishers" do
    # Player finished at 12:10 AM PT (before the day closes at 12:15 AM PT) -> included!
    finish_puzzle(YESTERDAY, player_id: @account.player_id, elapsed_ms: 45_000, completed_at: SEND_AT_PT - 5.minutes)
    # Faster anonymous finisher at 12:14 AM PT -> included!
    finish_puzzle(YESTERDAY, player_id: SecureRandom.uuid, elapsed_ms: 30_000, completed_at: SEND_AT_PT - 1.minute)
    # Even faster anonymous finisher recorded at 12:30 AM PT -> excluded from 12:15 AM PT standings even during 1:00 AM PT catch-up!
    finish_puzzle(YESTERDAY, player_id: SecureRandom.uuid, elapsed_ms: 15_000, completed_at: SEND_AT_PT + 15.minutes)

    counts = Reminder.run!(now: SEND_AT_PT + 45.minutes, pause: 0)
    assert_equal({ sent: 1 }, counts.to_h.symbolize_keys)

    mail = ResendMail.deliveries.sole
    assert_includes mail[:subject], "#2 of 2, top 100%"
    assert_includes mail[:html], "0:30"
    refute_includes mail[:html], "0:15"
  end

  test "includes both Puzzle and Daily Deal in a single email when both were played yesterday" do
    finish_puzzle(YESTERDAY, player_id: @account.player_id, elapsed_ms: 42_000)
    finish_daily(YESTERDAY, player_id: @account.player_id, elapsed_ms: 125_000)

    counts = Reminder.run!(now: SEND_AT_PT, pause: 0)
    assert_equal({ sent: 1 }, counts.to_h.symbolize_keys)
    assert_equal 1, ResendMail.deliveries.length, "at most one email per day per person"

    mail = ResendMail.deliveries.sole
    assert_includes mail[:html], "Puzzle ##{ClassicPuzzle.new(YESTERDAY).number}"
    assert_includes mail[:html], "Daily Deal ##{DailyPuzzle.new(YESTERDAY).number}"
    assert_equal 1, mail[:html].scan("-day streak").length, "a streak both games share is said once"
    assert_includes mail[:html], "1-day streak in both games"
    assert_includes mail[:text], "1-day streak in both games"
    assert_equal "puzzle,daily", ReminderDelivery.sole.kinds
  end

  test "names each game's streak when Puzzle and Daily Deal streaks differ" do
    finish_puzzle(YESTERDAY - 1.day, player_id: @account.player_id, elapsed_ms: 50_000)
    finish_puzzle(YESTERDAY, player_id: @account.player_id, elapsed_ms: 42_000)
    finish_daily(YESTERDAY, player_id: @account.player_id, elapsed_ms: 125_000)

    Reminder.run!(now: SEND_AT_PT, pause: 0)

    mail = ResendMail.deliveries.sole
    ["2-day Puzzle streak", "1-day Daily Deal streak"].each do |label|
      assert_includes mail[:html], label
      assert_includes mail[:text], label
    end
    refute_includes mail[:html], "in both games"
  end

  test "never sends a results email when the player did not play yesterday" do
    # Never played at all -> nothing sent.
    assert_empty Reminder.run!(now: SEND_AT_PT, pause: 0)
    assert_empty ResendMail.deliveries

    # Defense-in-depth inside deliver: refuses a results plan with empty results.
    bad_plan = Reminder::Plan.new(account: @account, deal_on: TODAY, result_on: YESTERDAY, email_type: "results", results: [])
    assert_equal :skipped, Reminder.deliver(bad_plan)
    assert_empty ResendMail.deliveries
  end

  test "nudge cadence: one nudge the day after a missed day, one more a week later, then nothing until they play again" do
    # Played on Nov 9.
    finish_puzzle(YESTERDAY, player_id: @account.player_id, elapsed_ms: 45_000)

    # Nov 10 12:15 AM PT: results email for Nov 9.
    assert_equal({ sent: 1 }, Reminder.run!(now: SEND_AT_PT, pause: 0).to_h.symbolize_keys)
    assert_equal "results", ReminderDelivery.last.email_type

    # Missed Nov 10 -> Nov 11 12:15 AM PT: nudge_1 ("you missed yesterday").
    assert_equal({ sent: 1 }, Reminder.run!(now: SEND_AT_PT + 1.day, pause: 0).to_h.symbolize_keys)
    assert_equal "nudge_1", ReminderDelivery.last.email_type
    assert_match(/missed yesterday/i, ResendMail.deliveries.last[:subject])
    assert_match(/missed yesterday/i, ResendMail.deliveries.last[:text])

    # Nov 12..Nov 17 (6 days between nudge_1 and nudge_2): silence.
    (2..7).each do |offset|
      assert_empty Reminder.run!(now: SEND_AT_PT + offset.days, pause: 0), "no email on day +#{offset}"
    end
    assert_equal 2, ResendMail.deliveries.length

    # Nov 18 12:15 AM PT (7 days after nudge_1): nudge_2.
    assert_equal({ sent: 1 }, Reminder.run!(now: SEND_AT_PT + 8.days, pause: 0).to_h.symbolize_keys)
    assert_equal "nudge_2", ReminderDelivery.last.email_type
    assert_match(/won’t email you again until you play/i, ResendMail.deliveries.last[:text])

    # Nov 19..Nov 30: nothing until they play again!
    (9..20).each do |offset|
      assert_empty Reminder.run!(now: SEND_AT_PT + offset.days, pause: 0), "silent after second nudge on day +#{offset}"
    end
    assert_equal 3, ResendMail.deliveries.length

    # Player comes back on Nov 25!
    comeback_day = Date.new(2026, 11, 25)
    finish_puzzle(comeback_day, player_id: @account.player_id, elapsed_ms: 39_000)

    # Nov 26 12:15 AM PT: results email resumes!
    comeback_send = Time.utc(2026, 11, 26, 8, 15)
    assert_equal({ sent: 1 }, Reminder.run!(now: comeback_send, pause: 0).to_h.symbolize_keys)
    assert_equal "results", ReminderDelivery.last.email_type

    # Misses Nov 26 -> Nov 27 12:15 AM PT: nudge_1 triggers again for the new gap.
    assert_equal({ sent: 1 }, Reminder.run!(now: comeback_send + 1.day, pause: 0).to_h.symbolize_keys)
    assert_equal "nudge_1", ReminderDelivery.last.email_type
  end

  test "only sends at 12:15 AM PT with catch-up window, and respects DST" do
    finish_puzzle(YESTERDAY, player_id: @account.player_id, elapsed_ms: 45_000)

    assert_empty Reminder.run!(now: SEND_AT_PT - 15.minutes, pause: 0), "midnight PT waits until 12:15 AM PT"
    assert_empty Reminder.run!(now: SEND_AT_PT - 1.minute, pause: 0), "12:14 AM PT waits until 12:15 AM PT"
    assert_empty Reminder.run!(now: SEND_AT_PT + Reminder::CATCH_UP, pause: 0), "past catch-up window (3:15 AM PT)"
    assert_equal 1, Reminder.run!(now: SEND_AT_PT + 2.hours, pause: 0)[:sent], "host down at 12:15 AM: caught up at 2:15 AM PT"

    # Daylight time (PDT = UTC-7): July 10 12:15 AM PT is 07:15 UTC.
    july_yesterday = Date.new(2027, 7, 9)
    finish_puzzle(july_yesterday, player_id: @account.player_id, elapsed_ms: 41_000)
    assert_empty Reminder.run!(now: Time.utc(2027, 7, 10, 7, 14), pause: 0)
    assert_equal 1, Reminder.run!(now: Time.utc(2027, 7, 10, 7, 15), pause: 0)[:sent]
  end

  test "legacy 8 AM reminder subscribers transition silently on day 1 with no re-opt-in or spurious nudges" do
    # Legacy active subscriber (8 AM Eastern, nil reminder_on_since, legacy delivery row with nil email_type).
    legacy_active = Account.create!(email: "legacy-active@example.com", player_id: SecureRandom.uuid,
                                    time_zone: "America/New_York", reminder_enabled: true, reminder_minutes: 480)
    legacy_active.update_columns(reminder_on_since: nil)
    ReminderDelivery.create!(account: legacy_active, local_on: YESTERDAY, deal_on: YESTERDAY,
                             status: "sent", email_type: nil, attempts: 1)
    finish_puzzle(YESTERDAY, player_id: legacy_active.player_id, elapsed_ms: 51_000)

    # Legacy dormant subscriber who hasn't played in 20 days -> silent on Day 1.
    legacy_dormant = Account.create!(email: "legacy-dormant@example.com", player_id: SecureRandom.uuid,
                                     time_zone: "Europe/London", reminder_enabled: true, reminder_minutes: 540)
    legacy_dormant.update_columns(reminder_on_since: nil)
    finish_puzzle(YESTERDAY - 20.days, player_id: legacy_dormant.player_id, elapsed_ms: 60_000)

    counts = Reminder.run!(now: SEND_AT_PT, pause: 0)
    assert_equal({ sent: 1 }, counts.to_h.symbolize_keys)
    assert_equal ["legacy-active@example.com"], ResendMail.deliveries.sole[:to]
    assert_equal "results", ReminderDelivery.find_by!(account: legacy_active, deal_on: TODAY).email_type
    assert_nil ReminderDelivery.find_by(account: legacy_dormant, deal_on: TODAY)
  end

  test "at most one email per day per person across repeated runs and races" do
    finish_puzzle(YESTERDAY, player_id: @account.player_id, elapsed_ms: 45_000)

    Reminder.run!(now: SEND_AT_PT, pause: 0)
    Reminder.run!(now: SEND_AT_PT + 5.minutes, pause: 0)
    Reminder.run!(now: SEND_AT_PT + 2.hours, pause: 0)
    assert_equal 1, ResendMail.deliveries.length
    assert_nil Reminder.due(@account, now: SEND_AT_PT)

    # Overlapping process racing on the same day loses the unique-index claim.
    plan = Reminder::Plan.new(account: @account, deal_on: TODAY, result_on: YESTERDAY, email_type: "results",
                              results: DailyStanding.results_for(@account.player_id, YESTERDAY, as_of: SEND_AT_PT))
    assert_equal :taken, Reminder.deliver(plan)
    assert_equal 1, ResendMail.deliveries.length
  end

  test "failed sends retry up to MAX_ATTEMPTS within the catch-up window" do
    finish_puzzle(YESTERDAY, player_id: @account.player_id, elapsed_ms: 45_000)
    failing = ResendMail::Result.new(ok: false, status: 429, error: "rate limited")

    ReminderMailer.stub(:deliver, failing) do
      Reminder.run!(now: SEND_AT_PT, pause: 0)
      Reminder.run!(now: SEND_AT_PT + 5.minutes, pause: 0)
    end
    assert_equal ["failed", 2], ReminderDelivery.sole.slice(:status, :attempts).values

    Reminder.run!(now: SEND_AT_PT + 10.minutes, pause: 0)
    assert_equal ["sent", 3], ReminderDelivery.sole.slice(:status, :attempts).values
    assert_equal 1, ResendMail.deliveries.length

    ReminderDelivery.sole.update!(status: "failed")
    assert_empty Reminder.run!(now: SEND_AT_PT + 15.minutes, pause: 0), "gives up after MAX_ATTEMPTS"
  end

  test "an error while building one email fails only that delivery, and abandoned sends are retried" do
    finish_puzzle(YESTERDAY, player_id: @account.player_id, elapsed_ms: 45_000)
    other = travel_to(SEND_AT_PT - 30.days) { Account.create!(email: "bo@example.com", player_id: SecureRandom.uuid, reminder_enabled: true) }
    finish_puzzle(YESTERDAY, player_id: other.player_id, elapsed_ms: 50_000)

    keys = []
    flaky = lambda do |plan, idempotency_key: nil|
      keys << idempotency_key
      raise "template broke" if plan.account == @account

      ResendMail::Result.new(ok: true, id: "ok")
    end
    travel_to SEND_AT_PT do
      ReminderMailer.stub(:deliver, flaky) { assert_equal({ failed: 1, sent: 1 }, Reminder.run!(pause: 0)) }
    end
    delivery = ReminderDelivery.find_by!(account: @account)
    assert_equal "failed", delivery.status
    assert keys.all?(&:present?)

    delivery.update_columns(status: "sending", updated_at: SEND_AT_PT)
    travel_to SEND_AT_PT + 5.minutes do
      assert_empty Reminder.run!(pause: 0), "a send in progress is left alone"
    end
    travel_to SEND_AT_PT + ReminderDelivery::STALE_AFTER + 1.minute do
      assert_equal({ sent: 1 }, Reminder.run!(pause: 0))
    end
    assert_equal "sent", delivery.reload.status
  end

  test "turned on after 12:15 AM PT waits until next 12:15 AM PT; turned off gets nothing" do
    late = Account.create!(email: "late@example.com", player_id: SecureRandom.uuid)
    finish_puzzle(YESTERDAY, player_id: late.player_id, elapsed_ms: 50_000)

    travel_to(SEND_AT_PT + 15.minutes) { late.update!(reminder_enabled: true) }
    assert_nil Reminder.due(late, now: SEND_AT_PT + 20.minutes)
    assert_equal SEND_AT_PT + 1.day, Reminder.next_at(late, now: SEND_AT_PT + 20.minutes)

    @account.update!(reminder_enabled: false)
    finish_puzzle(YESTERDAY, player_id: @account.player_id, elapsed_ms: 50_000)
    assert_empty Reminder.run!(now: SEND_AT_PT, pause: 0)
  end

  test "test send delivers preview without recording a delivery row" do
    assert Reminder.send_test!(@account, now: SEND_AT_PT + 6.hours).ok?
    assert_equal 1, ResendMail.deliveries.length
    assert_empty ReminderDelivery.all
    assert_includes ResendMail.deliveries.sole[:html], "#42 of 310"
  end

  test "play and unsubscribe tokens are signed and scoped to their purpose" do
    travel_to SEND_AT_PT
    play = Reminder.play_token(@account, TODAY)
    travel 10.minutes
    assert_equal play, Reminder.play_token(@account, TODAY), "a retried email carries the same link"
    unsub = Reminder.unsubscribe_token(@account)
    assert_equal @account, Reminder.account_for(:play, play)
    assert_equal @account, Reminder.account_for(:unsubscribe, unsub)
    assert_nil Reminder.account_for(:unsubscribe, play)
    assert_nil Reminder.account_for(:play, unsub)
    assert_nil Reminder.account_for(:play, "garbage")
    travel 3.days do
      assert_nil Reminder.account_for(:play, play), "play links expire"
      assert_equal @account, Reminder.account_for(:unsubscribe, unsub), "unsubscribe links don't"
    end
  end

  private

  def finish_daily(date, player_id: @account.player_id, elapsed_ms: 90_000, completed_at: nil)
    started = date.in_time_zone(DailyPuzzle::TIME_ZONE) + 12.hours
    finished_at = completed_at || (started + (elapsed_ms / 1000.0).seconds)
    game = SoloGame.create!(id: SecureRandom.uuid, player_id: player_id, seed: "1", status: "completed",
                            started_at: started, completed_at: finished_at, daily_on: date)
    SoloScore.create!(solo_game: game, player_id: player_id, elapsed_ms: elapsed_ms,
                      completed_at: finished_at, daily_on: date)
  end

  def finish_puzzle(date, player_id: @account.player_id, elapsed_ms: 40_000, completed_at: nil)
    started = date.in_time_zone(DailyPuzzle::TIME_ZONE) + 12.hours
    finished_at = completed_at || (started + (elapsed_ms / 1000.0).seconds)
    PuzzleRun.create!(id: SecureRandom.uuid, player_id: player_id, puzzle_on: date, cards: ClassicPuzzle.new(date).cards,
                      started_at: started, completed_at: finished_at, elapsed_ms: elapsed_ms)
  end
end
