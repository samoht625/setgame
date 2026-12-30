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

    # Deletes the signed-in account and its history, and hands back a fresh
    # anonymous player.
    def destroy
      account = current_account
      return render json: { error: "not_signed_in" }, status: :unauthorized unless account

      AccountDeletion.call(account)
      @current_account_session = nil
      cookies.delete(SESSION_COOKIE) unless bearer_token.present?
      @player_id = SecureRandom.uuid
      remember_player!(@player_id)
      expose_player!(@player_id)
      response.headers["Cache-Control"] = "no-store"
      render json: { ok: true }
    end
  end
end
