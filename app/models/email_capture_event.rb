# frozen_string_literal: true

# Tracks finish-screen email capture funnel events (prompts shown, emails
# submitted, emails confirmed), deduplicated per player, Pacific day, mode,
# and event type.
class EmailCaptureEvent < ApplicationRecord
  KINDS = %w[puzzle daily].freeze
  EVENT_TYPES = %w[shown submitted confirmed].freeze

  belongs_to :account, optional: true

  validates :player_id, presence: true
  validates :day_on, presence: true
  validates :kind, inclusion: { in: KINDS }
  validates :event_type, inclusion: { in: EVENT_TYPES }

  def self.record!(player_id:, day_on:, kind:, event_type:, account_id: nil, at: Time.current)
    return false unless player_id.present? && KINDS.include?(kind.to_s) && EVENT_TYPES.include?(event_type.to_s)

    create!(
      player_id: player_id,
      account_id: account_id,
      day_on: day_on,
      kind: kind.to_s,
      event_type: event_type.to_s,
      created_at: at
    )
    true
  rescue ActiveRecord::RecordNotUnique
    false
  end
end
