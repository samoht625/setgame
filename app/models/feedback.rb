# frozen_string_literal: true

# A piece of feedback left by a player in the app or on /support, or a
# leaderboard name report. Stored in SQLite and emailed by FeedbackAlert.
class Feedback < ApplicationRecord
  MIN_MESSAGE_LENGTH = 3
  MAX_MESSAGE_LENGTH = 2000
  MAX_CONTACT_LENGTH = 254
  MAX_PATH_LENGTH = 255
  MODES = %w[puzzle daily solo multiplayer stats archive blog].freeze

  before_validation :normalize_fields

  validates :message, presence: true, length: { minimum: MIN_MESSAGE_LENGTH, maximum: MAX_MESSAGE_LENGTH }
  validates :contact, length: { maximum: MAX_CONTACT_LENGTH }, allow_nil: true
  validates :path, length: { maximum: MAX_PATH_LENGTH }, allow_nil: true
  validates :mode, inclusion: { in: MODES }, allow_nil: true
  validates :player_id, format: { with: PlayerResolver::UUID_PATTERN }, allow_nil: true

  scope :recent, -> { order(created_at: :desc) }

  def self.normalize_path(raw)
    value = raw.to_s.strip
    return nil if value.empty? || !value.start_with?("/") || value.start_with?("//")

    clean = value.split(/[?#]/, 2).first.to_s
    return nil if clean.empty? || clean.match?(/[\x00-\x1f\x7f]/)

    clean.byteslice(0, MAX_PATH_LENGTH)
  end

  private

  def normalize_fields
    self.message = message.to_s.gsub(/\r\n?/, "\n").strip
    self.contact = contact.to_s.tr("\r\n", " ").strip.presence
    self.player_id = PlayerResolver.uuid?(player_id.to_s.strip) ? player_id.to_s.strip : nil
    self.path = self.class.normalize_path(path)
    normalized_mode = mode.to_s.strip.downcase
    self.mode = MODES.include?(normalized_mode) ? normalized_mode : nil
  end
end
