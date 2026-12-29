# frozen_string_literal: true

module Api
  # Account and player bootstrap for mobile and web clients.
  class MeController < BaseController
    def show
      account = current_account
      response.headers["Cache-Control"] = "no-store"

      render json: {
        signed_in: account.present?,
        account: account_payload(account),
        player: player_payload(current_player_id),
        reminder: {
          enabled: account ? account.reminder_enabled : false,
          on_since: account&.reminder_on_since&.iso8601
        }
      }
    end
  end
end
