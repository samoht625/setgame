# frozen_string_literal: true

# Builds and delivers the 12:15 AM Pacific results email and missed-day nudges.
# Every email includes RFC 8058 one-click unsubscribe headers plus a plain
# unsubscribe link in the body.
module ReminderMailer
  NAMES = { "daily" => "Daily Deal", "puzzle" => "Puzzle" }.freeze

  def self.deliver(plan, idempotency_key: nil)
    deliver_message(message(plan), plan.account.email, idempotency_key: idempotency_key)
  end

  def self.deliver_message(msg, to, idempotency_key: nil)
    ResendMail.deliver(to: to, subject: msg[:subject], html: msg[:html], text: msg[:text], headers: msg[:headers], idempotency_key: idempotency_key)
  end

  def self.message(plan, base: ApplicationHelper::SITE_URL)
    account = plan.account
    unsubscribe_url = "#{base}/reminders/unsubscribe?#{{ t: Reminder.unsubscribe_token(account) }.to_query}"
    headers = {
      "List-Unsubscribe" => "<#{unsubscribe_url}>",
      "List-Unsubscribe-Post" => "List-Unsubscribe=One-Click"
    }

    case plan.email_type
    when "results"
      results_message(plan, base: base, unsubscribe_url: unsubscribe_url, headers: headers)
    when "nudge_1", "nudge_2"
      nudge_message(plan, base: base, unsubscribe_url: unsubscribe_url, headers: headers)
    else
      raise ArgumentError, "unknown email_type: #{plan.email_type.inspect}"
    end
  end

  def self.results_message(plan, base:, unsubscribe_url:, headers:)
    primary = plan.results.first
    play_kind = plan.results.any? { |r| r.kind == "puzzle" } ? "puzzle" : primary.kind
    play_url = "#{base}/play?#{{ t: Reminder.play_token(plan.account, plan.deal_on), to: play_kind }.to_query}"
    cta_label = play_kind == "puzzle" ? "Play today’s puzzle" : "Play today’s Daily Deal"

    today_puzzle_number = ClassicPuzzle.new(plan.deal_on).number
    today_daily_number = DailyPuzzle.new(plan.deal_on).number
    today_number = play_kind == "puzzle" ? today_puzzle_number : today_daily_number

    subject = if plan.results.length > 1
      "Set Daily results · #{primary.game_name} ##{primary.number} (#{primary.rank_summary})"
    else
      "Set #{primary.game_name} ##{primary.number} results · #{primary.rank_summary}"
    end

    assigns = {
      date_label: plan.result_on.strftime("%b %-d"),
      results: plan.results,
      play_url: play_url,
      cta_label: cta_label,
      today_number: today_number,
      today_game_name: NAMES[play_kind],
      streak_labels: streak_labels(plan.results),
      preheader: plan.results.map { |r| "#{r.game_name} ##{r.number}: #{r.rank_summary} in #{DailyStanding.format_time(r.elapsed_ms)}" }.join(" · "),
      unsubscribe_url: unsubscribe_url
    }

    {
      subject: subject,
      html: ApplicationController.render(template: "reminder_mailer/results", formats: [:html], layout: false, assigns: assigns),
      text: ApplicationController.render(template: "reminder_mailer/results", formats: [:text], layout: false, assigns: assigns),
      headers: headers
    }
  end

  # The streaks worth telling, said once: one label for a single game or for
  # both games on the same count, otherwise one label per game.
  def self.streak_labels(results)
    running = results.select { |r| r.streak.to_i.positive? }
    return [] if running.empty?
    return running.map { |r| "#{r.streak}-day streak" } if results.length == 1

    if running.length == results.length && running.map(&:streak).uniq.length == 1
      ["#{running.first.streak}-day streak in both games"]
    else
      running.map { |r| "#{r.streak}-day #{r.game_name} streak" }
    end
  end

  def self.nudge_message(plan, base:, unsubscribe_url:, headers:)
    game = plan.preferred_game == "daily" ? "daily" : "puzzle"
    game_name = NAMES[game]
    today_number = game == "daily" ? DailyPuzzle.new(plan.deal_on).number : ClassicPuzzle.new(plan.deal_on).number
    yesterday_number = game == "daily" ? DailyPuzzle.new(plan.result_on).number : ClassicPuzzle.new(plan.result_on).number
    play_url = "#{base}/play?#{{ t: Reminder.play_token(plan.account, plan.deal_on), to: game }.to_query}"
    cta_label = game == "puzzle" ? "Play today’s puzzle" : "Play today’s Daily Deal"

    if plan.email_type == "nudge_1"
      subject = "You missed yesterday’s Set #{game_name} ##{yesterday_number}"
      headline = "You missed yesterday’s #{game_name}"
      line = "Today’s #{game_name} (##{today_number}) is live. Play today and we’ll email your final rank at 12:15 AM PT."
    else
      subject = "Set #{game_name} ##{today_number} is waiting"
      headline = "Today’s #{game_name} is ready"
      line = "It’s been a week since your last game. Jump back in whenever you’re ready — we won’t email you again until you play."
    end

    assigns = {
      headline: headline,
      line: line,
      play_url: play_url,
      cta_label: cta_label,
      unsubscribe_url: unsubscribe_url
    }

    {
      subject: subject,
      html: ApplicationController.render(template: "reminder_mailer/reminder", formats: [:html], layout: false, assigns: assigns),
      text: ApplicationController.render(template: "reminder_mailer/reminder", formats: [:text], layout: false, assigns: assigns),
      headers: headers
    }
  end
end
