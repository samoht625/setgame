# frozen_string_literal: true

# One daily email decision per account per Pacific day: the unique indexes
# on (account_id, deal_on) and (account_id, local_on) make sending idempotent
# across overlapping runs and retries.
class ReminderDelivery < ApplicationRecord
  STATUSES = %w[sending sent skipped failed].freeze
  EMAIL_TYPES = %w[results nudge_1 nudge_2].freeze
  MAX_ATTEMPTS = 3

  belongs_to :account

  validates :status, inclusion: { in: STATUSES }
  validates :email_type, inclusion: { in: EMAIL_TYPES }, allow_nil: true
end
