# frozen_string_literal: true

class AddPlayLinkUsedOnToAccounts < ActiveRecord::Migration[8.1]
  def change
    add_column :accounts, :play_link_used_on, :date
  end
end
