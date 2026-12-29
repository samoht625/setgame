# frozen_string_literal: true

# The sign-in / email confirmation message. Production keeps sign-in switched
# off until RESEND_API_KEY is set (see .enabled?).
module SignInMailer
  SUBJECT = "Sign in to Set Daily"
  # Asked for from the finish-screen results capture: the link confirms the
  # midnight PT results email and signs the browser in.
  CONFIRM_SUBJECT = "Confirm your Set Daily results email"

  def self.enabled?
    return false if ENV["SETGAME_SIGN_IN"] == "off"

    ResendMail.api_key.present? || !Rails.env.production?
  end

  def self.deliveries
    ResendMail.deliveries
  end

  # results_email (or legacy reminder): the link confirms the midnight results email.
  # Sending holds a request thread, so only one goes out at a time.
  SEND_LOCK = Mutex.new

  def self.deliver(to:, url:, code: nil, results_email: false, reminder: nil)
    return false unless SEND_LOCK.try_lock

    begin
      send_message(to: to, url: url, code: code, results_email: results_email, reminder: reminder)
    ensure
      SEND_LOCK.unlock
    end
  end

  def self.send_message(to:, url:, code:, results_email:, reminder:)
    confirm = results_email || reminder.present?
    assigns = { url: url, code: code, confirm: confirm }
    html = ApplicationController.render(template: "sign_in_mailer/sign_in", formats: [:html], layout: false, assigns: assigns)
    text = ApplicationController.render(template: "sign_in_mailer/sign_in", formats: [:text], layout: false, assigns: assigns)
    ResendMail.deliver(to: to, subject: confirm ? CONFIRM_SUBJECT : SUBJECT, html: html, text: text).ok?
  end
  private_class_method :send_message
end
