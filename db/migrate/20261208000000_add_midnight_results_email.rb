# frozen_string_literal: true

class AddMidnightResultsEmail < ActiveRecord::Migration[8.0]
  def change
    add_column :reminder_deliveries, :email_type, :string
    add_index :reminder_deliveries, %i[account_id email_type deal_on], name: "index_reminder_deliveries_on_account_type_deal"

    add_column :sign_in_tokens, :capture_source, :string
    add_column :sign_in_tokens, :capture_kind, :string
    add_column :sign_in_tokens, :player_id, :string

    create_table :email_capture_events do |t|
      t.string :player_id, null: false
      t.integer :account_id
      t.date :day_on, null: false
      t.string :kind, null: false
      t.string :event_type, null: false
      t.datetime :created_at, null: false
    end

    add_index :email_capture_events, %i[player_id day_on kind event_type], unique: true, name: "index_email_capture_events_unique"
    add_index :email_capture_events, %i[event_type day_on], name: "index_email_capture_events_on_type_and_day"
    add_index :email_capture_events, :account_id

    # Silently transition existing 8 AM reminder subscribers onto the 12:15 AM PT
    # results email without requiring re-opt-in or firing a notice email:
    # - ensure reminder_on_since is populated on enabled accounts (using created_at
    #   so they are immediately eligible on Day 1)
    # - normalize any out-of-range legacy reminder_minutes so future saves validate
    reversible do |dir|
      dir.up do
        execute <<~SQL.squish
          UPDATE accounts
          SET reminder_on_since = COALESCE(created_at, CURRENT_TIMESTAMP)
          WHERE reminder_enabled = 1 AND reminder_on_since IS NULL
        SQL
        execute <<~SQL.squish
          UPDATE accounts
          SET reminder_minutes = 480
          WHERE reminder_minutes IS NULL
             OR reminder_minutes < 0
             OR reminder_minutes > 1410
             OR (reminder_minutes % 30) != 0
        SQL
      end
    end
  end
end
