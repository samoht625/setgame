# frozen_string_literal: true

require "test_helper"

module Api
  class SoloGamesControllerTest < ActionDispatch::IntegrationTest
    setup do
      @player_id = SecureRandom.uuid
      @headers = { "X-Player-Id" => @player_id }
    end

    test "abandoned open games never lock a player out of new leaderboard games" do
      game_ids = (SoloGame::MAX_OPEN_PER_PLAYER + 2).times.map do
        post "/api/solo/games", headers: @headers
        assert_response :created
        JSON.parse(response.body).fetch("game_id")
      end

      open = SoloGame.open_games.where(player_id: @player_id)
      assert_operator open.count, :<=, SoloGame::MAX_OPEN_PER_PLAYER

      # The newest game (the one the player is actually playing) stays open;
      # the oldest abandoned ones are expired to make room.
      assert_includes open.pluck(:id), game_ids.last
      assert_equal "expired", SoloGame.find(game_ids.first).status
    end

    test "abandoning excess games only touches that player's games" do
      other_player = SecureRandom.uuid
      post "/api/solo/games", headers: { "X-Player-Id" => other_player }
      assert_response :created
      other_game_id = JSON.parse(response.body).fetch("game_id")

      (SoloGame::MAX_OPEN_PER_PLAYER + 1).times do
        post "/api/solo/games", headers: @headers
        assert_response :created
      end

      assert_equal "open", SoloGame.find(other_game_id).status
    end

    test "unfinished game progress is kept for its owner, only grows, and is capped" do
      post "/api/solo/games", headers: @headers
      game_id = JSON.parse(response.body).fetch("game_id")
      progress = ->(sets, headers: @headers) do
        post "/api/solo/games/#{game_id}/progress", params: { sets_found: sets }, headers: headers, as: :json
        assert_response :no_content
        SoloGame.find(game_id)
      end

      game = progress.call(4)
      assert_equal 4, game.sets_found
      assert_not_nil game.progress_at
      assert_equal 4, progress.call(2).sets_found
      assert_equal 4, progress.call(9, headers: { "X-Player-Id" => SecureRandom.uuid }).sets_found
      assert_equal SoloGame::MAX_SETS, progress.call(500).sets_found

      game.update!(status: "expired", sets_found: 3)
      assert_equal 5, progress.call(5).sets_found, "abandoned games still record how far they got"

      game.update!(started_at: (SoloGame::EXPIRES_AFTER + 1.minute).ago)
      assert_equal 5, progress.call(6).sets_found, "a game past its lifetime takes no more progress"

      game.mark_completed!(sets_found: 24)
      assert_equal 24, progress.call(26).sets_found, "a verified finish is never overwritten"
    end

    test "progress keeps an unfinished game's claims with their timing" do
      post "/api/solo/games", headers: @headers
      body = JSON.parse(response.body)
      game_id = body.fetch("game_id")
      real = play_to_completion(body.fetch("seed")).first(2)
      events = real.map { |e| e.merge(cards: e[:cards].reverse) } + [{ type: "claim", cards: [99, 5, 6], t_ms: 9500 }]
      post "/api/solo/games/#{game_id}/progress", params: { sets_found: 3, events: events }, headers: @headers, as: :json
      assert_response :no_content
      game = SoloGame.find(game_id)
      assert_equal real.map { |e| { "type" => "claim", "cards" => e[:cards], "t_ms" => e[:t_ms] } }, game.events
      assert_equal 3, game.sets_found
    end

    test "made-up claims don't reach the stats" do
      post "/api/solo/games", headers: @headers
      game_id = JSON.parse(response.body).fetch("game_id")
      fake = Array.new(5) { |i| { type: "claim", cards: [1, 2, 4], t_ms: (i + 1) * 10 } }
      post "/api/solo/games/#{game_id}/progress", params: { sets_found: 1, events: fake }, headers: @headers, as: :json
      game = SoloGame.find(game_id)
      assert_empty Array(game.events), "[1, 2, 4] isn't a set"
    end

    test "expire_stale! is throttled to once per interval and can be forced or reset" do
      stale_one = SoloGame.create!(id: SecureRandom.uuid, player_id: @player_id, seed: "1", status: "open", started_at: 8.days.ago)
      post "/api/solo/games", headers: @headers
      assert_response :created
      assert_equal "expired", stale_one.reload.status

      stale_two = SoloGame.create!(id: SecureRandom.uuid, player_id: @player_id, seed: "2", status: "open", started_at: 8.days.ago)
      post "/api/solo/games", headers: @headers
      assert_response :created
      assert_equal "open", stale_two.reload.status, "second create within 5 minutes skips global expire_stale!"

      travel SoloGame::EXPIRE_STALE_INTERVAL + 1.second do
        post "/api/solo/games", headers: @headers
        assert_response :created
        assert_equal "expired", stale_two.reload.status
      end

      stale_three = SoloGame.create!(id: SecureRandom.uuid, player_id: @player_id, seed: "3", status: "open", started_at: 8.days.ago)
      assert_equal 1, SoloGame.expire_stale!(force: true)
      assert_equal "expired", stale_three.reload.status
    end

    test "composite and partial performance indexes are installed" do
      conn = ActiveRecord::Base.connection
      score_indexes = conn.indexes(:solo_scores).map(&:name)
      game_indexes = conn.indexes(:solo_games).map(&:name)
      puzzle_indexes = conn.indexes(:puzzle_runs).map(&:name)

      assert_includes score_indexes, "index_solo_scores_on_player_id_and_daily_on"
      assert_includes score_indexes, "index_solo_scores_on_daily_on_and_elapsed_ms_and_completed_at"
      assert_includes score_indexes, "index_solo_scores_on_completed_at_and_elapsed_ms"
      assert_includes score_indexes, "index_solo_scores_on_player_id_and_elapsed_ms"
      assert_includes game_indexes, "index_solo_games_on_status_and_started_at"
      assert_includes game_indexes, "index_solo_games_on_player_id_and_status_and_started_at"
      assert_includes puzzle_indexes, "index_puzzle_runs_on_puzzle_on_and_elapsed_ms_and_completed_at"
      assert_includes puzzle_indexes, "index_puzzle_runs_on_player_id_and_completed_at"
    end
  end
end
