# frozen_string_literal: true

class AddCodeToSignInTokens < ActiveRecord::Migration[8.1]
  def change
    add_column :sign_in_tokens, :code_digest, :string
    add_column :sign_in_tokens, :code_attempts, :integer, default: 0, null: false
    add_index :sign_in_tokens, [ :email, :code_digest ]
  end
end
