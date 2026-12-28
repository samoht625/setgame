# frozen_string_literal: true

require "test_helper"

module Admin
  class EmailMetricsControllerTest < ActionDispatch::IntegrationTest
    TOKEN = "test-admin-secret-token-42-0123456789"

    test "fails closed with 404 when SETGAME_ADMIN_TOKEN is unset or blank" do
      with_admin_token(nil) do
        get "/admin/email_metrics"
        assert_response :not_found
        assert_equal "no-store", response.headers["Cache-Control"]
        assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]

        get "/admin/email_metrics.json", headers: { "Authorization" => "Bearer anything" }
        assert_response :not_found
      end

      with_admin_token("   ") do
        get "/admin/email_metrics"
        assert_response :not_found

        get "/admin/email_metrics.json", headers: { "X-Admin-Token" => "   " }
        assert_response :not_found
      end
    end

    test "redirects unauthenticated HTML requests to /admin/login without WWW-Authenticate Basic" do
      with_admin_token(TOKEN) do
        get "/admin/email_metrics"
        assert_response :found
        assert_redirected_to "/admin/login"
        assert_nil response.headers["WWW-Authenticate"]
        assert_equal "no-store", response.headers["Cache-Control"]
        assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]

        # HTTP Basic auth is removed completely — even with the valid token.
        get "/admin/email_metrics", headers: basic_auth("admin", TOKEN)
        assert_response :found
        assert_redirected_to "/admin/login"
        assert_nil response.headers["WWW-Authenticate"]
      end
    end

    test "rejects missing or invalid JSON credentials with 401 and no Basic challenge" do
      with_admin_token(TOKEN) do
        get "/admin/email_metrics.json"
        assert_response :unauthorized
        assert_nil response.headers["WWW-Authenticate"]
        assert_equal "no-store", response.headers["Cache-Control"]
        assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]

        get "/admin/email_metrics.json", headers: basic_auth("admin", TOKEN)
        assert_response :unauthorized
        assert_nil response.headers["WWW-Authenticate"]

        get "/admin/email_metrics.json", headers: { "Authorization" => "Bearer wrong-token" }
        assert_response :unauthorized

        get "/admin/email_metrics.json", headers: { "X-Admin-Token" => "wrong-token" }
        assert_response :unauthorized
      end
    end

    test "renders HTML via login session and JSON via Bearer or X-Admin-Token" do
      travel_to ActiveSupport::TimeZone[DailyPuzzle::TIME_ZONE].local(2026, 11, 19, 12, 0) do
        day_a = Date.new(2026, 11, 17)
        day_b = Date.new(2026, 11, 18)
        sub = Account.create!(email: "sub@example.com", player_id: SecureRandom.uuid,
                              reminder_enabled: true, created_at: ActiveSupport::TimeZone[DailyPuzzle::TIME_ZONE].local(2026, 11, 17, 9, 0))
        other = SecureRandom.uuid
        finish_puzzle(day_a, sub.player_id)
        finish_puzzle(day_b, sub.player_id)
        finish_puzzle(day_a, other)

        EmailCaptureEvent.record!(player_id: other, day_on: day_a, kind: "puzzle", event_type: "shown")
        EmailCaptureEvent.record!(player_id: sub.player_id, day_on: day_a, kind: "puzzle", event_type: "shown")
        EmailCaptureEvent.record!(player_id: sub.player_id, day_on: day_a, kind: "puzzle", event_type: "submitted")
        EmailCaptureEvent.record!(player_id: sub.player_id, day_on: day_a, kind: "puzzle", event_type: "confirmed", account_id: sub.id)
        ReminderDelivery.create!(account: sub, local_on: day_b, deal_on: day_b, status: "sent", email_type: "results", attempts: 1)

        with_admin_token(TOKEN) do
          post "/admin/login", params: { username: "admin", password: TOKEN }
          assert_redirected_to "/admin/email_metrics"

          get "/admin/email_metrics"
          assert_response :success
          assert_equal "no-store", response.headers["Cache-Control"]
          assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
          assert_select "meta[name='robots'][content='noindex, nofollow']"
          assert_select "h1", "Results email metrics"
          assert_select "form[action='/admin/logout'][method='post'] input[name='_method'][value='delete']"
          assert_select "form[action='/admin/logout'] button[type='submit']", "Sign out"
          assert_includes response.body, "50.0%"
          assert_includes response.body, "1 confirmed / 2 shown"
          assert_includes response.body, "100.0%"
          assert_includes response.body, "0.0%"
          refute_includes response.body, "sub@example.com"

          # Fresh client without cookie: JSON still accepts Bearer and X-Admin-Token.
          reset!
          get "/admin/email_metrics.json", headers: { "Authorization" => "Bearer #{TOKEN}" }
          assert_response :success
          assert_equal "no-store", response.headers["Cache-Control"]
          assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]

          get "/admin/email_metrics.json", headers: { "X-Admin-Token" => TOKEN }
          assert_response :success
          body = JSON.parse(response.body)
          assert_equal 50.0, body["capture_rate"]
          assert_equal 1, body["emails_confirmed"]
          assert_equal 2, body["prompts_shown"]
          assert_equal 1, body["active_subscribers"]
          assert_equal({ "returned" => 1, "total" => 1, "rate" => 100.0 }, body["subscribers"])
          assert_equal({ "returned" => 0, "total" => 1, "rate" => 0.0 }, body["others"])
          assert_equal 1, body.dig("deliveries", "results")
        end
      end
    end

    private

    def basic_auth(user, pass)
      { "Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials(user, pass) }
    end

    def with_admin_token(value)
      previous = ENV["SETGAME_ADMIN_TOKEN"]
      value.nil? ? ENV.delete("SETGAME_ADMIN_TOKEN") : ENV["SETGAME_ADMIN_TOKEN"] = value
      yield
    ensure
      previous.nil? ? ENV.delete("SETGAME_ADMIN_TOKEN") : ENV["SETGAME_ADMIN_TOKEN"] = previous
    end

    def finish_puzzle(date, player_id)
      started = date.in_time_zone(DailyPuzzle::TIME_ZONE) + 14.hours
      PuzzleRun.create!(id: SecureRandom.uuid, player_id: player_id, puzzle_on: date, cards: [],
                        started_at: started, completed_at: started + 45.seconds, elapsed_ms: 45_000)
    end
  end
end
