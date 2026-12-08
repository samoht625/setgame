# frozen_string_literal: true

# Aggregate, anonymous metrics for the 12:15 AM PT results email loop:
#   1. Finish-screen email capture rate (prompts shown vs. emails confirmed)
#   2. Next-day return rate for subscribers vs. everyone else (last WINDOW_DAYS
#      days whose next Pacific day has fully completed).
#   3. Delivery counts by email type over the last WINDOW_DAYS days.
module EmailMetrics
  WINDOW_DAYS = 30
  ZONE = DailyPuzzle::TIME_ZONE

  module_function

  def compute(now: Time.current, window_days: WINDOW_DAYS)
    today = DailyPuzzle.today(now).date
    capture = capture_metrics
    retention = next_day_return(today: today, window_days: window_days)
    active_subscribers = Account.with_reminder.count
    deliveries = delivery_metrics(today: today, window_days: window_days)

    capture.merge(
      active_subscribers: active_subscribers,
      window_days: window_days,
      subscribers: retention[:subscribers],
      others: retention[:others],
      deliveries: deliveries,
      has_data: capture[:prompts_shown].positive? ||
        capture[:emails_confirmed].positive? ||
        active_subscribers.positive? ||
        retention[:subscribers][:total].positive? ||
        retention[:others][:total].positive?
    )
  end

  def capture_metrics
    counts = EmailCaptureEvent.group(:event_type).count
    shown = counts.fetch("shown", 0)
    submitted = counts.fetch("submitted", 0)
    confirmed = counts.fetch("confirmed", 0)
    {
      prompts_shown: shown,
      emails_submitted: submitted,
      emails_confirmed: confirmed,
      capture_rate: shown.positive? ? (confirmed * 100.0 / shown).round(1) : nil
    }
  end

  def delivery_metrics(today:, window_days: WINDOW_DAYS)
    since = today - (window_days - 1).days
    sent = ReminderDelivery.where(status: "sent", deal_on: since..today).group(:email_type).count
    failed = ReminderDelivery.where(status: "failed", deal_on: since..today).count
    {
      results: sent.fetch("results", 0),
      nudge_1: sent.fetch("nudge_1", 0),
      nudge_2: sent.fetch("nudge_2", 0),
      failed: failed
    }
  end

  # For every daily finisher (player_id, day) in the completed window
  # (today - window_days - 1 .. today - 2), checks whether that player played
  # any daily game on day + 1, split by whether they were subscribed to the
  # 12:15 AM PT results email for day + 1.
  def next_day_return(today:, window_days: WINDOW_DAYS)
    end_day = today - 2.days
    start_day = end_day - (window_days - 1).days
    return empty_return if end_day < start_day

    completed_by_day = Hash.new { |h, k| h[k] = Set.new }
    PuzzleRun.finished.where(puzzle_on: start_day..end_day).pluck(:puzzle_on, :player_id).each do |day, pid|
      completed_by_day[day] << pid
    end
    SoloScore.where(daily_on: start_day..end_day).pluck(:daily_on, :player_id).each do |day, pid|
      completed_by_day[day] << pid
    end
    return empty_return if completed_by_day.empty?

    next_range = (start_day + 1.day)..(end_day + 1.day)
    active_next_by_day = Hash.new { |h, k| h[k] = Set.new }
    PuzzleRun.where(puzzle_on: next_range).pluck(:puzzle_on, :player_id).each do |day, pid|
      active_next_by_day[day] << pid
    end
    SoloGame.where(daily_on: next_range).pluck(:daily_on, :player_id).each do |day, pid|
      active_next_by_day[day] << pid
    end
    SoloScore.where(daily_on: next_range).pluck(:daily_on, :player_id).each do |day, pid|
      active_next_by_day[day] << pid
    end

    # Players currently subscribed (with account creation time) plus any
    # historical (player_id, next_day) that actually received a sent email.
    subscribed_since = Account.with_reminder.pluck(:player_id, :created_at).to_h
    emailed_days = ReminderDelivery.joins(:account)
      .where(status: "sent", deal_on: next_range)
      .pluck("accounts.player_id", :deal_on)
      .to_set

    sub_total = 0
    sub_returned = 0
    other_total = 0
    other_returned = 0

    completed_by_day.each do |day, players|
      next_day = day + 1.day
      next_send_at = next_day.in_time_zone(ZONE).beginning_of_day + Reminder::SEND_OFFSET
      returned_set = active_next_by_day[next_day]

      players.each do |pid|
        created_at = subscribed_since[pid]
        subscriber = emailed_days.include?([pid, next_day]) || (created_at && created_at <= next_send_at)
        returned = returned_set.include?(pid)
        if subscriber
          sub_total += 1
          sub_returned += 1 if returned
        else
          other_total += 1
          other_returned += 1 if returned
        end
      end
    end

    {
      subscribers: bucket(sub_returned, sub_total),
      others: bucket(other_returned, other_total)
    }
  end

  def bucket(returned, total)
    {
      returned: returned,
      total: total,
      rate: total.positive? ? (returned * 100.0 / total).round(1) : nil
    }
  end

  def empty_return
    { subscribers: bucket(0, 0), others: bucket(0, 0) }
  end
end
