# frozen_string_literal: true

module Api
  # APNs device registration and per-device push reminder preferences.
  class DevicesController < BaseController
    def create
      normalized = DeviceToken.normalize_token(params[:token])
      device = DeviceToken.find_by(token: normalized)
      existed = device.present?
      device ||= DeviceToken.new(token: normalized)

      device.player_id = current_player_id
      device.account_id = current_account&.id
      device.disabled_at = nil
      device.last_seen_at = Time.current

      apply_attributes(device, creating: !existed)

      if device.save
        response.headers["Cache-Control"] = "no-store"
        render json: { device: device.as_api_json }, status: existed ? :ok : :created
      else
        render json: { error: "invalid_device", details: device.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def update
      device = scoped_devices.find_by(id: params[:id])
      return render json: { error: "not_found" }, status: :not_found unless device

      device.last_seen_at = Time.current
      apply_attributes(device, creating: false)

      if device.save
        response.headers["Cache-Control"] = "no-store"
        render json: { device: device.as_api_json }
      else
        render json: { error: "invalid_device", details: device.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def destroy
      device = scoped_devices.find_by(id: params[:id])
      return render json: { error: "not_found" }, status: :not_found unless device

      device.destroy!
      response.headers["Cache-Control"] = "no-store"
      render json: { ok: true }
    end

    private

    def scoped_devices
      if current_account
        DeviceToken.where(account_id: current_account.id).or(DeviceToken.where(player_id: current_player_id))
      else
        DeviceToken.where(player_id: current_player_id, account_id: nil)
      end
    end

    def apply_attributes(device, creating:)
      device.platform = params[:platform] if params.key?(:platform)
      device.environment = params[:environment] if params.key?(:environment)
      device.push_enabled = ActiveModel::Type::Boolean.new.cast(params[:push_enabled]) if params.key?(:push_enabled) && !params[:push_enabled].nil?
      device.reminder_minutes = params[:reminder_minutes] if params.key?(:reminder_minutes)
      device.time_zone = params[:time_zone] if params.key?(:time_zone)

      if creating
        device.platform ||= "ios"
        device.environment ||= "production"
        device.reminder_minutes = DeviceToken::DEFAULT_REMINDER_MINUTES if device.reminder_minutes.nil?
        device.time_zone ||= DeviceToken::DEFAULT_TIME_ZONE
      end
    end
  end
end
