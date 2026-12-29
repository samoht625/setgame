# frozen_string_literal: true

namespace :reminders do
  desc "Send due 12:15 AM Pacific results and missed-day nudge emails (run every 5 minutes by setgame-reminders.timer)"
  task send: :environment do
    logger = ActiveSupport::Logger.new($stdout)
    counts = Reminder.run!(logger: logger)
    logger.info("[Reminder] run #{counts.empty? ? 'nothing due' : counts.map { |k, v| "#{k}=#{v}" }.join(' ')}")
  end

  desc "Send one test email now, outside the schedule: rails reminders:test[email] or reminders:test[email,nudge_1]"
  task :test, [:email, :email_type] => :environment do |_t, args|
    account = Account.find_by!(email: Account.normalize_email(args[:email]))
    email_type = args[:email_type].presence || "results"
    result = Reminder.send_test!(account, logger: ActiveSupport::Logger.new($stdout), email_type: email_type)
    puts(result.ok? ? "accepted by Resend: id=#{result.id}" : "refused: status=#{result.status} #{result.error}")
  end

  desc "Send due daily iOS APNs push reminders (run every 15 minutes by setgame-push-reminders.timer)"
  task send_push: :environment do
    logger = ActiveSupport::Logger.new($stdout)
    counts = PushReminder.run!(logger: logger)
    logger.info("[PushReminder] run #{counts.empty? ? 'nothing due' : counts.map { |k, v| "#{k}=#{v}" }.join(' ')}")
  end
end
