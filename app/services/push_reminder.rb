# frozen_string_literal: true

# Daily iOS push notification reminder scheduler (run every 15 minutes by
# setgame-push-reminders.timer via `rails reminders:send_push`).
#
# Independent of the 12:15 AM Pacific email reminder (`Reminder`): enabling or
# sending push reminders NEVER suppresses email reminders.
module PushReminder
  CATCH_UP = 3.hours
  DEEP_LINK = "setdaily://puzzle"

  module_function

  def run!(now: Time.current, logger: Rails.logger, http_client: nil)
    counts = Hash.new(0)
    puzzle_on = DailyPuzzle.today(now).date
    summaries = {}

    DeviceToken.active.includes(:account).find_each do |device|
      next unless due?(device, now: now, puzzle_on: puzzle_on)

      payload = payload_for(device, puzzle_on: puzzle_on, now: now, summaries: summaries)

      if !ApnsClient.configured? && !Rails.env.test? && http_client.nil?
        ApnsClient.deliver(device_token: device, payload: payload, logger: logger)
        counts[:skipped] += 1
        next
      end

      previous_notified_on = device.last_notified_on
      claimed = DeviceToken.where(id: device.id)
        .where("last_notified_on IS NULL OR last_notified_on < ?", puzzle_on)
        .update_all(last_notified_on: puzzle_on, updated_at: now) == 1
      next unless claimed

      result = ApnsClient.deliver(device_token: device, payload: payload, logger: logger, http_client: http_client, now: now)
      if result.ok?
        counts[:sent] += 1
        logger.info("[PushReminder] sent device_id=#{device.id} puzzle_on=#{puzzle_on} apns_id=#{result.apns_id}")
      elsif result.unregistered?
        counts[:unregistered] += 1
      elsif result.skipped?
        DeviceToken.where(id: device.id, last_notified_on: puzzle_on).update_all(last_notified_on: previous_notified_on)
        counts[:skipped] += 1
      else
        DeviceToken.where(id: device.id, last_notified_on: puzzle_on).update_all(last_notified_on: previous_notified_on)
        counts[:failed] += 1
      end
    rescue StandardError => e
      counts[:failed] += 1
      logger.error("[PushReminder] device_id=#{device.id} #{e.class}: #{e.message}")
    end

    counts
  end

  def due?(device, now: Time.current, puzzle_on: DailyPuzzle.today(now).date)
    return false unless device.push_enabled? && device.disabled_at.nil?
    return false unless in_reminder_window?(device, now: now)
    return false if already_notified?(device, puzzle_on: puzzle_on)
    return false if completed_today?(device, puzzle_on: puzzle_on)

    true
  end

  def in_reminder_window?(device, now: Time.current)
    zone = ActiveSupport::TimeZone[device.time_zone] || ActiveSupport::TimeZone[DeviceToken::DEFAULT_TIME_ZONE]
    local_now = now.in_time_zone(zone)
    today_target = local_now.to_date.in_time_zone(zone) + device.reminder_minutes.minutes
    yesterday_target = (local_now.to_date - 1.day).in_time_zone(zone) + device.reminder_minutes.minutes

    (now >= today_target && now < today_target + CATCH_UP) ||
      (now >= yesterday_target && now < yesterday_target + CATCH_UP)
  end

  def already_notified?(device, puzzle_on:)
    return true if device.last_notified_on.present? && device.last_notified_on >= puzzle_on

    scope = DeviceToken.where(player_id: player_ids_for(device))
    scope = scope.or(DeviceToken.where(account_id: device.account_id)) if device.account_id.present?
    scope.where("last_notified_on >= ?", puzzle_on).exists?
  end

  def completed_today?(device, puzzle_on:)
    PuzzleRun.finished.where(player_id: player_ids_for(device), puzzle_on: puzzle_on).exists?
  end

  def player_ids_for(device)
    ids = [ device.player_id ]
    ids << device.account.player_id if device.account&.player_id.present?
    ids.uniq
  end

  def payload_for(device, puzzle_on:, now: Time.current, summaries: {})
    today_puzzle = ClassicPuzzle.new(puzzle_on)
    yesterday_on = puzzle_on - 1.day
    closes_at = DailyPuzzle.closes_at(yesterday_on)
    as_of = now >= closes_at ? closes_at : nil
    summary = summaries[yesterday_on] ||= DailyStanding.day_summary("puzzle", yesterday_on, as_of: as_of)

    yesterday_result = player_ids_for(device).lazy.filter_map do |pid|
      DailyStanding.for_player("puzzle", yesterday_on, pid, summary: summary, as_of: as_of)
    end.first

    body = if yesterday_result
      if yesterday_result.streak.to_i.positive?
        "Yesterday's Set Puzzle: ##{yesterday_result.rank} of #{yesterday_result.total} · #{yesterday_result.streak}-day streak. Today's puzzle is ready!"
      else
        "Yesterday's Set Puzzle: ##{yesterday_result.rank} of #{yesterday_result.total}. Today's puzzle is ready!"
      end
    else
      "Today's Set Daily ##{today_puzzle.number} is ready!"
    end

    {
      aps: {
        alert: {
          title: "Set Daily",
          body: body
        },
        sound: "default"
      },
      deep_link: DEEP_LINK,
      puzzle_number: today_puzzle.number
    }
  end
end
