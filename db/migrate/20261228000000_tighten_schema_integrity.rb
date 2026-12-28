# frozen_string_literal: true

class TightenSchemaIntegrity < ActiveRecord::Migration[8.1]
  def up
    create_table :site_settings do |t|
      t.string :key, null: false
      t.string :value, null: false
      t.timestamps
      t.index :key, unique: true
    end
    launch = select_value("SELECT MIN(daily_on) FROM solo_games WHERE daily_on IS NOT NULL")
    if launch
      execute sanitize(["INSERT INTO site_settings (key, value, created_at, updated_at) VALUES ('daily_launch_date', ?, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)", launch])
    end

    # Rows the new constraints would refuse.
    execute "DELETE FROM solo_scores WHERE solo_game_id NOT IN (SELECT id FROM solo_games)"
    execute <<~SQL
      DELETE FROM solo_scores WHERE daily_on IS NOT NULL AND id NOT IN (
        SELECT id FROM (
          SELECT id, ROW_NUMBER() OVER (PARTITION BY player_id, daily_on ORDER BY completed_at, id) AS rn
          FROM solo_scores WHERE daily_on IS NOT NULL
        ) WHERE rn = 1
      )
    SQL
    execute "UPDATE email_capture_events SET account_id = NULL WHERE account_id IS NOT NULL AND account_id NOT IN (SELECT id FROM accounts)"

    remove_index :solo_scores, name: "index_solo_scores_on_player_id_and_daily_on"
    add_index :solo_scores, [:player_id, :daily_on], unique: true, where: "daily_on IS NOT NULL", name: "index_solo_scores_on_player_id_and_daily_on"
    remove_index :solo_scores, name: "index_solo_scores_on_daily_on_and_elapsed_ms"
    add_foreign_key :solo_scores, :solo_games, column: :solo_game_id, on_delete: :cascade
    add_foreign_key :email_capture_events, :accounts, on_delete: :nullify

    remove_index :puzzle_runs, name: "index_puzzle_runs_on_player_id"
    remove_index :puzzle_runs, name: "index_puzzle_runs_on_puzzle_on_and_elapsed_ms"
    remove_index :solo_games, name: "index_solo_games_on_player_id"
    remove_index :solo_games, name: "index_solo_games_on_status"
    remove_index :reminder_deliveries, name: "index_reminder_deliveries_on_account_id"
    add_index :sign_in_tokens, :created_at
  end

  def down
    remove_index :sign_in_tokens, :created_at
    add_index :reminder_deliveries, :account_id
    add_index :solo_games, :status
    add_index :solo_games, :player_id
    add_index :puzzle_runs, [:puzzle_on, :elapsed_ms]
    add_index :puzzle_runs, :player_id
    remove_foreign_key :email_capture_events, :accounts
    remove_foreign_key :solo_scores, column: :solo_game_id
    add_index :solo_scores, [:daily_on, :elapsed_ms]
    remove_index :solo_scores, name: "index_solo_scores_on_player_id_and_daily_on"
    add_index :solo_scores, [:player_id, :daily_on], where: "daily_on IS NOT NULL", name: "index_solo_scores_on_player_id_and_daily_on"
    drop_table :site_settings
  end

  private

  def sanitize(args)
    ActiveRecord::Base.sanitize_sql_array(args)
  end
end
