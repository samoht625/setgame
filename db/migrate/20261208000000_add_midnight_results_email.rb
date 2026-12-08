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
  end
end
