# frozen_string_literal: true

# A native mobile device registered for APNs daily push reminders.
# Works for both signed-in accounts and anonymous players.
class DeviceToken < ApplicationRecord
  PLATFORMS = %w[ios].freeze
  ENVIRONMENTS = %w[sandbox production].freeze
  DEFAULT_REMINDER_MINUTES = 480
  DEFAULT_TIME_ZONE = "America/Los_Angeles"
  TOKEN_PATTERN = /\A[0-9a-f]{32,256}\z/

  belongs_to :account, optional: true

  before_validation :normalize_fields

  validates :player_id, presence: true
  validates :token, presence: true, uniqueness: true, format: { with: TOKEN_PATTERN }
  validates :platform, inclusion: { in: PLATFORMS }
  validates :environment, inclusion: { in: ENVIRONMENTS }
  validates :reminder_minutes, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 1439 }
  validate :time_zone_must_be_valid

  scope :active, -> { where(push_enabled: true, disabled_at: nil) }

  def self.normalize_token(raw)
    raw.to_s.gsub(/[\s<>]/, "").downcase
  end

  def as_api_json
    {
      id: id,
      platform: platform,
      environment: environment,
      push_enabled: push_enabled,
      reminder_minutes: reminder_minutes,
      time_zone: time_zone
    }
  end

  private

  def normalize_fields
    self.token = self.class.normalize_token(token) if token.present?
    self.platform = platform.to_s.strip.downcase.presence || "ios"
    self.environment = environment.to_s.strip.downcase.presence || "production"
    self.time_zone = time_zone.to_s.strip.presence || DEFAULT_TIME_ZONE
  end

  def time_zone_must_be_valid
    return if SignInToken.valid_time_zone(time_zone).present?

    errors.add(:time_zone, "is not a valid IANA time zone")
  end
end
