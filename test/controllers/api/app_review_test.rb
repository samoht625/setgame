# frozen_string_literal: true

require "test_helper"

module Api
  # What App Review looks for: account deletion, a demo sign-in and
  # moderated leaderboard names.
  class AppReviewTest < ActionDispatch::IntegrationTest
    DAY = Date.new(2026, 12, 20)

    setup do
      SignInMailer.deliveries.clear
    end

    test "DELETE /api/me removes the account and everything stored about its player" do
      account = Account.create!(email: "gone@example.com", player_id: SecureRandom.uuid)
      player = account.player_id
      merged = SecureRandom.uuid
      PlayerMerge.create!(account: account, from_player_id: merged, to_player_id: player)
      other = SecureRandom.uuid

      [ player, other ].each do |id|
        PuzzleRun.create!(id: SecureRandom.uuid, player_id: id, puzzle_on: DAY, cards: ClassicPuzzle.new(DAY).cards,
                          started_at: 1.hour.ago, completed_at: 1.hour.ago, elapsed_ms: 30_000)
        game = SoloGame.create!(id: SecureRandom.uuid, player_id: id, seed: DailyPuzzle.new(DAY).seed.to_s, status: "completed",
                                started_at: 1.hour.ago, daily_on: DAY)
        SoloScore.create!(solo_game: game, player_id: id, elapsed_ms: 90_000, completed_at: 1.hour.ago, daily_on: DAY)
      end
      PlayerSetting.choose_two_card!(player, true)
      PlayerSource.record(player, "web", "/")
      Feedback.create!(message: "hello there", player_id: player)
      DeviceToken.create!(player_id: player, account_id: account.id, token: "b" * 64)
      EmailCaptureEvent.record!(player_id: merged, account_id: account.id, day_on: DAY, kind: "puzzle", event_type: "confirmed")
      ReminderDelivery.create!(account: account, local_on: DAY, deal_on: DAY, status: "sent")
      SignInToken.issue!(email: account.email)
      _session, token = AccountSession.start!(account)

      delete "/api/me", headers: { "Authorization" => "Bearer #{token}", "X-Player-Id" => player }
      assert_response :success
      refute_equal player, response.headers["X-Player-Id"]

      assert_not Account.exists?(account.id)
      [ AccountSession, PlayerMerge, ReminderDelivery, SignInToken, DeviceToken, EmailCaptureEvent, Feedback, PlayerSetting, PlayerSource ].each do |model|
        assert_equal 0, model.count, model.name
      end
      assert_equal [ other ], PuzzleRun.pluck(:player_id)
      assert_equal [ other ], SoloGame.pluck(:player_id)
      assert_equal [ other ], SoloScore.pluck(:player_id)

      delete "/api/me", headers: { "Authorization" => "Bearer #{token}" }
      assert_response :unauthorized
    end

    test "deleting the only player of a day keeps a board that would otherwise change" do
      account = Account.create!(email: "solo@example.com", player_id: SecureRandom.uuid)
      seed = (DailyPuzzle.new(DAY).seed + 1).to_s
      SoloGame.create!(id: SecureRandom.uuid, player_id: account.player_id, seed: seed, started_at: 1.hour.ago, daily_on: DAY)

      AccountDeletion.call(account)

      assert_equal seed.to_i, DailyPuzzle.new(DAY).seed
      assert_equal 0, SoloGame.where(player_id: account.player_id).count
      assert_equal DAY, DailyPuzzle.launch_date
    end

    test "the review address signs in with its configured code and is sent no email" do
      with_review("review@example.com", "424242") do
        post "/api/sign_in", params: { email: "Review@example.com" }, as: :json
        assert_response :success
        assert_empty SignInMailer.deliveries

        post "/api/sign_in/redeem", params: { email: "review@example.com", code: "111111" }, as: :json
        assert_response :unprocessable_entity

        post "/api/sign_in/redeem", params: { email: "review@example.com", code: "424242" }, as: :json
        assert_response :success
        body = JSON.parse(response.body)
        assert_equal "review@example.com", body.dig("account", "email")
        assert_equal false, body.dig("account", "reminder_enabled")

        post "/api/sign_in", params: { email: "someone@example.com" }, as: :json
        assert_equal 1, SignInMailer.deliveries.size
      end

      assert_nil ReviewSignIn.code_for("review@example.com"), "off unless configured"
    end

    test "offensive leaderboard names are refused and ordinary ones kept" do
      [ "Sh1t Head", "f u c k", "BigDick", "ass" ].each { |name| assert_nil PlayerName.sanitize(name), name }
      [ "MapleFox", "Cassie", "Scunthorpe", "Dickens", "Player 42" ].each { |name| assert_equal name, PlayerName.sanitize(name) }
    end

    private

    def with_review(email, code)
      ENV["SETGAME_REVIEW_EMAIL"] = email
      ENV["SETGAME_REVIEW_CODE"] = code
      yield
    ensure
      ENV.delete("SETGAME_REVIEW_EMAIL")
      ENV.delete("SETGAME_REVIEW_CODE")
    end
  end
end
