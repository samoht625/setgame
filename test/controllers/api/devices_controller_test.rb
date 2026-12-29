# frozen_string_literal: true

require "test_helper"

module Api
  class DevicesControllerTest < ActionDispatch::IntegrationTest
    TOKEN_A = "a1b2c3d4" * 8
    TOKEN_B = "deadbeef" * 8

    test "anonymous player can register, upsert, update, and delete their own device" do
      player_id = SecureRandom.uuid
      headers = { "X-Player-Id" => player_id }

      post "/api/devices",
           params: { token: TOKEN_A, environment: "sandbox", reminder_minutes: 510, time_zone: "America/New_York" },
           headers: headers,
           as: :json
      assert_response :created
      device_json = JSON.parse(response.body).fetch("device")
      device_id = device_json["id"]
      assert_equal "ios", device_json["platform"]
      assert_equal "sandbox", device_json["environment"]
      assert_equal true, device_json["push_enabled"]
      assert_equal 510, device_json["reminder_minutes"]
      assert_equal "America/New_York", device_json["time_zone"]

      # Mark disabled, then re-POST the same token: clears disabled_at and preserves preferences.
      DeviceToken.find(device_id).update!(disabled_at: 1.day.ago)
      post "/api/devices", params: { token: TOKEN_A.upcase }, headers: headers, as: :json
      assert_response :ok
      upserted = JSON.parse(response.body).fetch("device")
      assert_equal device_id, upserted["id"]
      assert_equal 510, upserted["reminder_minutes"]
      assert_nil DeviceToken.find(device_id).disabled_at

      # PATCH updates preferences.
      patch "/api/devices/#{device_id}",
            params: { push_enabled: false, reminder_minutes: 600, time_zone: "Europe/London", environment: "production" },
            headers: headers,
            as: :json
      assert_response :ok
      updated = JSON.parse(response.body).fetch("device")
      assert_equal false, updated["push_enabled"]
      assert_equal 600, updated["reminder_minutes"]
      assert_equal "Europe/London", updated["time_zone"]
      assert_equal "production", updated["environment"]

      # Invalid reminder_minutes or time_zone is refused.
      patch "/api/devices/#{device_id}", params: { reminder_minutes: 1440 }, headers: headers, as: :json
      assert_response :unprocessable_entity
      patch "/api/devices/#{device_id}", params: { time_zone: "Mars/Olympus" }, headers: headers, as: :json
      assert_response :unprocessable_entity

      # Another player cannot update or delete this device.
      other_headers = { "X-Player-Id" => SecureRandom.uuid }
      patch "/api/devices/#{device_id}", params: { push_enabled: true }, headers: other_headers, as: :json
      assert_response :not_found
      delete "/api/devices/#{device_id}", headers: other_headers
      assert_response :not_found

      # Owner can delete it.
      delete "/api/devices/#{device_id}", headers: headers
      assert_response :ok
      assert_equal({ "ok" => true }, JSON.parse(response.body))
      refute DeviceToken.exists?(device_id)
    end

    test "Bearer-authenticated account registers and scopes devices to account_id" do
      account = Account.create!(email: "ios-push@example.com", player_id: SecureRandom.uuid)
      _session, raw_token = AccountSession.start!(account)
      auth = { "Authorization" => "Bearer #{raw_token}" }

      post "/api/devices", params: { token: TOKEN_B }, headers: auth, as: :json
      assert_response :created
      device_id = JSON.parse(response.body).dig("device", "id")

      record = DeviceToken.find(device_id)
      assert_equal account.player_id, record.player_id
      assert_equal account.id, record.account_id
      assert_equal 480, record.reminder_minutes
      assert_equal "America/Los_Angeles", record.time_zone
      assert_equal "production", record.environment

      # Another signed-in account gets 404.
      other = Account.create!(email: "other@example.com", player_id: SecureRandom.uuid)
      _, other_token = AccountSession.start!(other)
      patch "/api/devices/#{device_id}",
            params: { push_enabled: false },
            headers: { "Authorization" => "Bearer #{other_token}" },
            as: :json
      assert_response :not_found

      # Owning account can update and delete.
      patch "/api/devices/#{device_id}", params: { reminder_minutes: 450 }, headers: auth, as: :json
      assert_response :ok
      assert_equal 450, JSON.parse(response.body).dig("device", "reminder_minutes")

      delete "/api/devices/#{device_id}", headers: auth
      assert_response :ok
      refute DeviceToken.exists?(device_id)
    end
  end
end
