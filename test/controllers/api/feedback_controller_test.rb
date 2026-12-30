# frozen_string_literal: true

require "test_helper"
require "minitest/mock"

module Api
  class FeedbackControllerTest < ActionDispatch::IntegrationTest
    test "persists feedback with message, optional contact, player_id, route context, and timestamps" do
      player_id = SecureRandom.uuid
      post "/api/feedback",
        params: {
          message: "  Really enjoying two-card mode on mobile.  ",
          contact: "  fan@example.com ",
          path: "/daily",
          mode: "daily",
          website: ""
        },
        headers: { "X-Player-Id" => player_id, "Origin" => "http://www.example.com" },
        as: :json

      assert_response :created
      body = JSON.parse(response.body)
      assert_equal true, body["ok"]
      assert body["id"].present?
      assert body["created_at"].present?

      saved = Feedback.find(body["id"])
      assert_equal "Really enjoying two-card mode on mobile.", saved.message
      assert_equal "fan@example.com", saved.contact
      assert_equal player_id, saved.player_id
      assert_equal "/daily", saved.path
      assert_equal "daily", saved.mode
      assert saved.created_at.present?
      assert saved.updated_at.present?
    end

    test "persists anonymous feedback when contact is omitted" do
      player_id = SecureRandom.uuid
      post "/api/feedback",
        params: { message: "Keyboard shortcuts would be neat.", path: "/practice", mode: "solo" },
        headers: { "X-Player-Id" => player_id },
        as: :json

      assert_response :created
      saved = Feedback.sole
      assert_nil saved.contact
      assert_equal player_id, saved.player_id
      assert_equal "/practice", saved.path
      assert_equal "solo", saved.mode
    end

    test "links feedback to signed-in account player_id" do
      account = Account.create!(email: "signedin@example.com", player_id: SecureRandom.uuid)
      _record, token = SignInToken.issue!(email: account.email, return_to: "/daily")
      post "/signin", params: { token: token }
      assert_response :redirect

      post "/api/feedback",
        params: { message: "Archive infinite scroll feels smooth!", contact: account.email, path: "/archive", mode: "archive" },
        as: :json

      assert_response :created
      saved = Feedback.sole
      assert_equal account.player_id, saved.player_id
      assert_equal account.email, saved.contact
      assert_equal "/archive", saved.path
      assert_equal "archive", saved.mode
    end

    test "rejects honeypot submissions cleanly without persisting" do
      post "/api/feedback",
        params: {
          message: "Buy cheap widgets now!",
          contact: "bot@spam.example",
          website: "https://spam.example",
          path: "/",
          mode: "puzzle"
        },
        headers: { "X-Player-Id" => SecureRandom.uuid },
        as: :json

      assert_response :unprocessable_entity
      assert_equal "rejected", JSON.parse(response.body)["error"]
      assert_equal 0, Feedback.count
    end

    test "rejects invalid message and contact lengths without persisting" do
      player = { "X-Player-Id" => SecureRandom.uuid }

      post "/api/feedback", params: { message: "  no  " }, headers: player, as: :json
      assert_response :unprocessable_entity
      assert_equal "message_too_short", JSON.parse(response.body)["error"]

      post "/api/feedback", params: { message: "x" * (Feedback::MAX_MESSAGE_LENGTH + 1) }, headers: player, as: :json
      assert_response :unprocessable_entity
      assert_equal "message_too_long", JSON.parse(response.body)["error"]

      post "/api/feedback",
        params: { message: "Valid message body", contact: "a" * (Feedback::MAX_CONTACT_LENGTH + 1) },
        headers: player,
        as: :json
      assert_response :unprocessable_entity
      assert_equal "contact_too_long", JSON.parse(response.body)["error"]

      assert_equal 0, Feedback.count
    end

    test "rate limits repeated submissions per player and resets after the window" do
      player = { "X-Player-Id" => SecureRandom.uuid }

      FeedbackController::MAX_PER_PLAYER.times do |i|
        post "/api/feedback", params: { message: "Feedback note number #{i + 1}" }, headers: player, as: :json
        assert_response :created
      end

      post "/api/feedback", params: { message: "One too many from this player" }, headers: player, as: :json
      assert_response :too_many_requests
      assert_equal "rate_limited", JSON.parse(response.body)["error"]
      assert_equal FeedbackController::MAX_PER_PLAYER, Feedback.count

      travel FeedbackController::RATE_WINDOW + 1.second do
        post "/api/feedback", params: { message: "Allowed again after cooldown" }, headers: player, as: :json
        assert_response :created
      end
    end

    test "rate limits repeated submissions per IP across distinct players" do
      FeedbackController::MAX_PER_IP.times do |i|
        post "/api/feedback",
          params: { message: "IP limit test note #{i + 1}" },
          headers: { "X-Player-Id" => SecureRandom.uuid },
          as: :json
        assert_response :created
      end

      post "/api/feedback",
        params: { message: "Blocked by per-IP limit" },
        headers: { "X-Player-Id" => SecureRandom.uuid },
        as: :json
      assert_response :too_many_requests
      assert_equal "rate_limited", JSON.parse(response.body)["error"]
      assert_equal FeedbackController::MAX_PER_IP, Feedback.count
    end

    teardown do
      ENV.delete("SETGAME_FEEDBACK_ALERT_EMAIL")
      ResendMail.deliveries.clear
    end

    test "emails an alert for feedback and name reports when an alert address is set" do
      ResendMail.deliveries.clear
      post "/api/feedback", params: { message: "No alert configured" }, as: :json
      assert_response :created
      assert_empty ResendMail.deliveries

      with_alert_address do
        post "/api/feedback", params: { message: "Help <b>please</b>", contact: "fan@example.com", path: "/support" }, as: :json
        assert_response :created
        post "/api/feedback", params: { message: "Reported leaderboard name: rude (player 1)", path: "/ios/report-name" }, as: :json
        assert_response :created
      end

      feedback, report = ResendMail.deliveries
      assert_equal [ "owner@example.com" ], feedback[:to]
      assert_match(/feedback/, feedback[:subject])
      assert_includes feedback[:text], "fan@example.com"
      assert_includes feedback[:html], "Help &lt;b&gt;please&lt;/b&gt;"
      assert_match(/leaderboard name report/, report[:subject])
    end

    test "a failed alert does not break feedback" do
      attempted = false
      failing = lambda do |**|
        attempted = true
        raise "mail is down"
      end
      with_alert_address do
        ResendMail.stub(:deliver, failing) do
          post "/api/feedback", params: { message: "Saved anyway" }, as: :json
        end
      end
      assert attempted
      assert_response :created
      assert_equal "Saved anyway", Feedback.sole.message
    end

    test "refuses cross-origin writes" do
      post "/api/feedback",
        params: { message: "Cross origin attempt" },
        headers: { "X-Player-Id" => SecureRandom.uuid, "Origin" => "https://evil.example" },
        as: :json

      assert_response :forbidden
      assert_equal "forbidden_origin", JSON.parse(response.body)["error"]
      assert_equal 0, Feedback.count
    end

    private

    def with_alert_address
      ENV["SETGAME_FEEDBACK_ALERT_EMAIL"] = "owner@example.com"
      yield
    end
  end
end
