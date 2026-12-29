# frozen_string_literal: true

module Api
  # Revokes the current Bearer (or cookie) AccountSession.
  class SessionsController < BaseController
    def destroy
      current_account&.account_sessions&.delete_all if params[:everywhere] == "1"
      end_account_session!
      response.headers["Cache-Control"] = "no-store"
      render json: { ok: true }
    end
  end
end
