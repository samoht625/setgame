# frozen_string_literal: true

require "test_helper"

module Api
  class MobileAuthTest < ActionDispatch::IntegrationTest
    setup do
      SignInMailer.deliveries.clear
    end

    test "POST /api/sign_in emails both the magic link and a 6-digit numeric code" do
      player_id = SecureRandom.uuid
      post "/api/sign_in", params: { email: "ios@example.com", time_zone: "America/Los_Angeles" },
                           headers: { "X-Player-Id" => player_id }, as: :json
      assert_response :success

      mail = SignInMailer.deliveries.sole
      assert_match %r{/signin\?token=}, mail[:text]
      assert_match %r{/signin\?token=}, mail[:html]
      code = mail[:text][/6-digit code in the app:\s*(\d{6})/, 1]
      assert_match(/\A\d{6}\z/, code)
      assert_includes mail[:html], code

      record = SignInToken.find_by!(email: "ios@example.com")
      refute_equal code, record.code_digest
      assert record.code_digest.present?
    end

    test "POST /api/sign_in/redeem with 6-digit code issues Bearer token, merges anonymous history, and works with GET /api/me" do
      # Existing account has an older run; anonymous iOS player has today's run and a registered device.
      account = Account.create!(email: "player@example.com", player_id: SecureRandom.uuid, reminder_enabled: true)
      anon_id = SecureRandom.uuid
      day = Date.new(2026, 12, 28)
      run = PuzzleRun.create!(
        id: SecureRandom.uuid,
        player_id: anon_id,
        puzzle_on: day,
        cards: ClassicPuzzle.new(day).cards,
        started_at: 2.hours.ago,
        completed_at: 1.hour.ago,
        elapsed_ms: 42_000,
        display_name: "Tido"
      )
      device = DeviceToken.create!(player_id: anon_id, token: "a" * 64, environment: "sandbox")
      PlayerSetting.choose_two_card!(account.player_id, true)

      post "/api/sign_in", params: { email: "player@example.com" },
                           headers: { "X-Player-Id" => anon_id }, as: :json
      assert_response :success
      code = SignInMailer.deliveries.last[:text][/6-digit code in the app:\s*(\d{6})/, 1]
      assert code.present?

      # Simulate native mobile client: no cookies, no Origin header, only X-Player-Id + X-Player-Key.
      reset!
      post "/api/sign_in/redeem",
           params: { email: "player@example.com", code: code },
           headers: { "X-Player-Id" => anon_id },
           as: :json
      assert_response :success
      assert_equal "no-store", response.headers["Cache-Control"]

      body = JSON.parse(response.body)
      raw_token = body["token"]
      assert raw_token.is_a?(String) && raw_token.length >= 20
      assert_equal account.id, body.dig("account", "id")
      assert_equal "player@example.com", body.dig("account", "email")
      assert_equal true, body.dig("account", "reminder_enabled")
      assert_equal account.player_id, body.dig("player", "id")
      assert_equal "Tido", body.dig("player", "display_name")
      assert_equal true, body.dig("player", "two_card_mode")

      # Anonymous history and device followed the merge into the account.
      assert_equal account.player_id, run.reload.player_id
      assert_equal account.player_id, device.reload.player_id
      assert_equal account.id, device.account_id

      # Single-use: redeeming the same code again fails.
      reset!
      post "/api/sign_in/redeem", params: { email: "player@example.com", code: code }, as: :json
      assert_response :unprocessable_entity

      # Bearer auth works on GET /api/me with no cookies or Origin header.
      reset!
      get "/api/me", headers: { "Authorization" => "Bearer #{raw_token}" }
      assert_response :success
      assert_equal "no-store", response.headers["Cache-Control"]
      assert_equal account.player_id, response.headers["X-Player-Id"]
      me = JSON.parse(response.body)
      assert_equal true, me["signed_in"]
      assert_equal account.id, me.dig("account", "id")
      assert_equal "player@example.com", me.dig("account", "email")
      assert_equal account.player_id, me.dig("player", "id")
      assert_equal "Tido", me.dig("player", "display_name")
      assert_equal true, me.dig("player", "two_card_mode")
      assert_equal true, me.dig("reminder", "enabled")
      assert me.dig("reminder", "on_since").present?

      # DELETE /api/session revokes the Bearer token.
      reset!
      delete "/api/session", headers: { "Authorization" => "Bearer #{raw_token}" }
      assert_response :success
      assert_equal({ "ok" => true }, JSON.parse(response.body))
      assert_nil AccountSession.authenticate(raw_token)

      # Revoked Bearer token now returns anonymous /api/me.
      reset!
      get "/api/me", headers: { "Authorization" => "Bearer #{raw_token}" }
      assert_response :success
      anon_me = JSON.parse(response.body)
      assert_equal false, anon_me["signed_in"]
      assert_nil anon_me["account"]
      assert_equal false, anon_me.dig("reminder", "enabled")
      assert_nil anon_me.dig("reminder", "on_since")
    end

    test "POST /api/sign_in/redeem with magic link token issues Bearer token and invalidates its 6-digit code" do
      anon_id = SecureRandom.uuid
      post "/api/sign_in", params: { email: "magic@example.com" },
                           headers: { "X-Player-Id" => anon_id }, as: :json
      assert_response :success

      mail_text = SignInMailer.deliveries.last[:text]
      magic_token = CGI.unescape(mail_text[/token=([\w\-%]+)/, 1])
      code = mail_text[/6-digit code in the app:\s*(\d{6})/, 1]

      reset!
      post "/api/sign_in/redeem", params: { token: magic_token }, headers: { "X-Player-Id" => anon_id }, as: :json
      assert_response :success
      body = JSON.parse(response.body)
      assert body["token"].present?
      assert_equal "magic@example.com", body.dig("account", "email")
      assert_equal anon_id, body.dig("player", "id")

      # The paired 6-digit code is also spent.
      reset!
      post "/api/sign_in/redeem", params: { email: "magic@example.com", code: code }, as: :json
      assert_response :unprocessable_entity
    end

    test "6-digit code locks after too many failed attempts" do
      _record, _token, code = SignInToken.issue!(email: "lock@example.com")
      wrong = code == "000000" ? "111111" : "000000"

      SignInToken::MAX_CODE_ATTEMPTS.times do
        assert_nil SignInToken.redeem_code(email: "lock@example.com", code: wrong)
      end

      assert_nil SignInToken.redeem_code(email: "lock@example.com", code: code)
    end

    test "GET /api/me works for anonymous callers with X-Player-Id and X-Player-Key" do
      anon_id = SecureRandom.uuid
      PlayerSetting.choose_two_card!(anon_id, true)

      get "/api/me", headers: { "X-Player-Id" => anon_id }
      assert_response :success
      assert_equal "no-store", response.headers["Cache-Control"]
      assert_equal anon_id, response.headers["X-Player-Id"]

      me = JSON.parse(response.body)
      assert_equal false, me["signed_in"]
      assert_nil me["account"]
      assert_equal anon_id, me.dig("player", "id")
      assert_equal true, me.dig("player", "two_card_mode")
      assert_equal false, me.dig("reminder", "enabled")
      assert_nil me.dig("reminder", "on_since")
    end

    test "GET /.well-known/apple-app-site-association serves valid AASA JSON with placeholder or APPLE_TEAM_ID" do
      old_team = ENV["APPLE_TEAM_ID"]
      old_apns_team = ENV["APNS_TEAM_ID"]
      ENV.delete("APPLE_TEAM_ID")
      ENV.delete("APNS_TEAM_ID")

      get "/.well-known/apple-app-site-association"
      assert_response :success
      assert_includes response.content_type, "application/json"
      body = JSON.parse(response.body)
      detail = body.dig("applinks", "details", 0)
      assert_equal "TEAM_ID_PLACEHOLDER.app.setdaily.ios", detail["appID"]
      assert_equal [ "TEAM_ID_PLACEHOLDER.app.setdaily.ios" ], detail["appIDs"]
      assert_equal [ "/signin*" ], detail["paths"]
      assert_equal "/signin*", detail.dig("components", 0, "/")

      ENV["APPLE_TEAM_ID"] = "ABCDE12345"
      get "/.well-known/apple-app-site-association"
      assert_response :success
      detail = JSON.parse(response.body).dig("applinks", "details", 0)
      assert_equal "ABCDE12345.app.setdaily.ios", detail["appID"]
      assert_equal [ "ABCDE12345.app.setdaily.ios" ], detail["appIDs"]
    ensure
      old_team ? ENV["APPLE_TEAM_ID"] = old_team : ENV.delete("APPLE_TEAM_ID")
      old_apns_team ? ENV["APNS_TEAM_ID"] = old_apns_team : ENV.delete("APNS_TEAM_ID")
    end
  end
end
