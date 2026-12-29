# frozen_string_literal: true

class CreateDeviceTokens < ActiveRecord::Migration[8.1]
  def change
    create_table :device_tokens do |t|
      t.string :player_id, null: false
      t.integer :account_id
      t.string :token, null: false
      t.string :platform, default: "ios", null: false
      t.string :environment, default: "production", null: false
      t.boolean :push_enabled, default: true, null: false
      t.integer :reminder_minutes, default: 480, null: false
      t.string :time_zone, default: "America/Los_Angeles", null: false
      t.datetime :last_seen_at
      t.date :last_notified_on
      t.datetime :disabled_at

      t.timestamps
    end

    add_index :device_tokens, :token, unique: true
    add_index :device_tokens, :player_id
    add_index :device_tokens, :account_id
    add_index :device_tokens, [ :push_enabled, :disabled_at ]
    add_foreign_key :device_tokens, :accounts, on_delete: :nullify
  end
end
