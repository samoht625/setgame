# frozen_string_literal: true

# A one-tap sign-in link: short-lived, single-use, stored only as a digest.
class SignInToken < ApplicationRecord
  LIFETIME = 30.minutes
  # Names the link the browser asked for, so opening it there signs in without a confirm step.
  REQUEST_COOKIE = :setgame_sign_in_request
  # Requests per hour; past this the request is refused without sending.
  PER_EMAIL_PER_HOUR = 5
  PER_IP_PER_HOUR = 20
  # Across the whole site, to protect the sending domain and its quota.
  GLOBAL_PER_HOUR = 200
  RETURN_PATHS = %w[/ /daily /puzzle /practice /m].freeze
  CAPTURE_SOURCES = %w[finish menu expired].freeze
  CODE_PATTERN = /\A\d{6}\z/
  MAX_CODE_ATTEMPTS = 5

  def self.digest(token)
    OpenSSL::Digest::SHA256.hexdigest(token.to_s)
  end

  def self.code_digest(email, code)
    OpenSSL::HMAC.hexdigest("SHA256", code_secret, "#{email}:#{code}")
  end

  def self.code_secret
    @code_secret ||= Rails.application.key_generator.generate_key("setgame sign in code", 32)
  end

  def self.rate_limited?(email:, ip:)
    recent = where("created_at > ?", 1.hour.ago)
    recent.where(email: email).count >= PER_EMAIL_PER_HOUR ||
      (ip.present? && recent.where(ip: RateLimit.client(ip)).count >= PER_IP_PER_HOUR) ||
      recent.count >= GLOBAL_PER_HOUR
  end

  # issue! unless the limits are reached, checked and written as one step.
  def self.issue_within_limits!(email:, ip:, **attrs)
    transaction do
      issue!(email: email, ip: ip, **attrs) unless rate_limited?(email: email, ip: ip)
    end
  end

  # Returns [record, raw_token, raw_code].
  def self.issue!(email:, ip: nil, return_to: nil, time_zone: nil, reminder_minutes: nil, capture_source: nil, capture_kind: nil, player_id: nil)
    token = SecureRandom.urlsafe_base64(32)
    code = ReviewSignIn.code_for(email) || format("%06d", SecureRandom.random_number(1_000_000))
    source = capture_source.to_s
    kind = capture_kind.to_s
    record = create!(
      email: email,
      token_digest: digest(token),
      code_digest: code_digest(email, code),
      ip: ip.present? ? RateLimit.client(ip) : nil,
      return_to: RETURN_PATHS.include?(return_to) ? return_to : "/",
      time_zone: valid_time_zone(time_zone),
      reminder_minutes: reminder_minutes,
      capture_source: CAPTURE_SOURCES.include?(source) ? source : nil,
      capture_kind: EmailCaptureEvent::KINDS.include?(kind) ? kind : nil,
      player_id: PlayerResolver.uuid?(player_id) ? player_id : nil,
      expires_at: LIFETIME.from_now,
      created_at: Time.current
    )
    [record, token, code]
  end

  # Uses up the token and returns its record, or nil when it's unknown,
  # expired, or already used. A forwarded email or a link left in browser
  # history can't sign anyone in again.
  def self.redeem(token)
    return nil unless token.is_a?(String) && token.length.between?(20, 100)

    digest = digest(token)
    record = find_by(token_digest: digest)
    return nil unless record && ActiveSupport::SecurityUtils.secure_compare(record.token_digest, digest)
    return nil if record.expires_at <= Time.current
    return nil unless where(id: record.id, used_at: nil).update_all(used_at: Time.current) == 1

    record.reload
  end

  # Uses up a 6-digit numeric code for an email and returns its record, or nil
  # when unknown, expired, already used, or locked after too many failed tries.
  def self.redeem_code(email:, code:)
    normalized_email = Account.normalize_email(email)
    normalized_code = code.to_s.strip
    return nil unless normalized_email && normalized_code.match?(CODE_PATTERN)

    now = Time.current
    digest = code_digest(normalized_email, normalized_code)
    active = where(email: normalized_email, used_at: nil)
      .where("expires_at > ?", now)
      .where("code_attempts < ?", MAX_CODE_ATTEMPTS)

    record = active.find_by(code_digest: digest)
    if record && ActiveSupport::SecurityUtils.secure_compare(record.code_digest, digest)
      return record.reload if where(id: record.id, used_at: nil).update_all(used_at: now) == 1

      return nil
    end

    active.update_all("code_attempts = code_attempts + 1")
    nil
  end

  def usable?
    used_at.nil? && expires_at > Time.current
  end

  def results_email?
    reminder_minutes.present? || capture_source == "finish"
  end

  # The record for a token, expired or not, without using it; nil when unknown.
  def self.peek(token)
    return nil unless token.is_a?(String) && token.length.between?(20, 100)

    find_by(token_digest: digest(token))
  end

  def self.valid_time_zone(zone)
    zone = zone.to_s
    zone if zone.length <= 64 && zone.match?(%r{\A[A-Za-z_]+(/[A-Za-z0-9_+\-]+)*\z}) && TZInfo::Timezone.all_identifiers.include?(zone)
  end
end
