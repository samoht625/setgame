# frozen_string_literal: true

# Emails each new piece of feedback, leaderboard name reports included, to
# SETGAME_FEEDBACK_ALERT_EMAIL. Off when that is unset. The feedback is
# already saved, so a failed alert is only logged.
module FeedbackAlert
  REPORT_PATH = "/ios/report-name"
  REPORT_PREFIX = "Reported leaderboard name:"

  def self.recipient
    ENV["SETGAME_FEEDBACK_ALERT_EMAIL"].to_s.strip.presence
  end

  def self.deliver(feedback)
    to = recipient
    return unless to

    message = compose(feedback, to)
    # Puma has few request threads; don't hold one while Resend answers.
    if Rails.env.test?
      send_message(message)
    else
      Thread.new { send_message(message) }
    end
  rescue StandardError => e
    log_failure(e)
  end

  def self.report?(feedback)
    feedback.path == REPORT_PATH || feedback.message.start_with?(REPORT_PREFIX)
  end

  def self.compose(feedback, to)
    kind = report?(feedback) ? "leaderboard name report" : "feedback"
    details = {
      "Reply to" => feedback.contact || "(none given)",
      "Page" => feedback.path,
      "Mode" => feedback.mode,
      "Player" => feedback.player_id,
      "Received" => feedback.created_at.utc.iso8601,
      "Feedback ID" => feedback.id
    }.compact.map { |label, value| "#{label}: #{value}" }.join("\n")

    {
      to: to,
      subject: "Set Daily #{kind} ##{feedback.id}",
      text: "#{feedback.message}\n\n--\n#{details}\n",
      html: "<div style=\"white-space:pre-wrap;font-family:sans-serif\">#{ERB::Util.html_escape(feedback.message)}</div>" \
            "<hr><div style=\"white-space:pre-wrap;font-family:sans-serif;color:#555\">#{ERB::Util.html_escape(details)}</div>",
      idempotency_key: "feedback-alert-#{feedback.id}-#{feedback.created_at.to_i}"
    }
  end

  def self.send_message(message)
    result = ResendMail.deliver(**message)
    Rails.logger.error("[FeedbackAlert] Not sent: #{message[:subject]}") unless result.ok?
  rescue StandardError => e
    log_failure(e)
  end

  def self.log_failure(error)
    Rails.logger.error("[FeedbackAlert] Not sent: #{error.class}: #{error.message}")
    nil
  end

  private_class_method :compose, :send_message, :log_failure
end
