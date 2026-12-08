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
  def self.deliver(to:, url:, results_email: false, reminder: nil)
    confirm = results_email || reminder.present?
    assigns = { url: url, confirm: confirm }
    html = ApplicationController.render(template: "sign_in_mailer/sign_in", formats: [:html], layout: false, assigns: assigns)
    text = ApplicationController.render(template: "sign_in_mailer/sign_in", formats: [:text], layout: false, assigns: assigns)
    ResendMail.deliver(to: to, subject: confirm ? CONFIRM_SUBJECT : SUBJECT, html: html, text: text).ok?
  end
end
