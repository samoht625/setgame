# frozen_string_literal: true

# In-app feedback submitted by players, reviewed weekly directly from SQLite.
class CreateFeedbacks < ActiveRecord::Migration[8.0]
  def change
    create_table :feedbacks do |t|
      t.text :message, null: false
      t.string :contact
      t.string :player_id
      t.string :path
      t.string :mode
      t.timestamps

      t.index :created_at
      t.index :player_id
    end
  end
end
