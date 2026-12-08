# frozen_string_literal: true

module Api
  class SoloScoresController < BaseController
    def create
      game = SoloGame.find_by(id: params[:game_id])
      events = normalize_events(params[:events])

      verification = SoloReplay::Verifier.new(
        solo_game: game,
        player_id: current_player_id,
        elapsed_ms: params[:elapsed_ms],
        events: events
      ).call

      unless verification[:ok]
        return render json: { error: verification[:error] }, status: :unprocessable_entity
      end

      display_name = sanitize_name(params[:display_name])

      score = DailyPuzzle.record_finish(game.daily_on) do |now|
        SoloScore.create!(
          solo_game: game,
          player_id: current_player_id,
          display_name: display_name,
          elapsed_ms: params[:elapsed_ms].to_i,
          completed_at: now,
          events: events,
          daily_on: game.daily_on,
          misses: params[:misses].presence&.to_i&.clamp(0, 9_999)
        ).tap { game.mark_completed!(sets_found: events.length) }
      end
      return render json: { error: "day_closed" }, status: :unprocessable_entity unless score

      if game.daily_on
        puzzle = DailyPuzzle.new(game.daily_on)
        return render json: {
          ok: true,
          score: serialize_score(score),
          daily: {
            date: puzzle.date.iso8601,
            number: puzzle.number,
            rank: puzzle.rank_of(score),
            total: puzzle.total,
            streak: puzzle.streak_for(current_player_id)
          }
        }
      end

      personal = SoloScore.personal_bests(player_id: current_player_id)
      render json: {
        ok: true,
        score: serialize_score(score),
        previous_best_ms: SoloScore.regular.where(player_id: current_player_id).where.not(id: score.id).minimum(:elapsed_ms),
        personal_bests: {
          daily: personal[:daily]&.elapsed_ms,
          weekly: personal[:weekly]&.elapsed_ms,
          monthly: personal[:monthly]&.elapsed_ms,
          all_time: personal[:all_time]&.elapsed_ms
        },
        is_personal_best: {
          daily: personal[:daily]&.id == score.id,
          weekly: personal[:weekly]&.id == score.id,
          monthly: personal[:monthly]&.id == score.id
        }
      }
    rescue ActiveRecord::RecordNotUnique
      render json: { error: "already_completed" }, status: :unprocessable_entity
    rescue ActiveRecord::RecordInvalid => e
      render json: { error: "invalid_score", message: e.message }, status: :unprocessable_entity
    end

    def leaderboard
      period = params[:period].to_s
      unless SoloScore::PERIODS.include?(period)
        return render json: { error: "invalid_period" }, status: :bad_request
      end

      limit = [[params.fetch(:limit, 20).to_i, 1].max, 100].min
      rows = SoloScore.leaderboard(period: period, limit: limit)

      render json: {
        period: period,
        entries: rows.map { |s| serialize_score(s) }
      }
    end

    def personal_bests
      personal = SoloScore.personal_bests(player_id: current_player_id)
      render json: {
        daily: personal[:daily] && serialize_score(personal[:daily]),
        weekly: personal[:weekly] && serialize_score(personal[:weekly]),
        monthly: personal[:monthly] && serialize_score(personal[:monthly]),
        all_time: personal[:all_time] && serialize_score(personal[:all_time])
      }
    end

    private

    def serialize_score(score)
      {
        player_id: score.player_id,
        display_name: score.display_name,
        elapsed_ms: score.elapsed_ms,
        completed_at: score.completed_at.iso8601
      }
    end

    def sanitize_name(name)
      PlayerName.sanitize(name)
    end

    def normalize_events(raw)
      return [] unless raw.is_a?(Array)

      raw.first(SoloGame::MAX_SETS + 1).map do |e|
        next {} unless e.is_a?(Hash) || e.is_a?(ActionController::Parameters)

        h = e.respond_to?(:to_unsafe_h) ? e.to_unsafe_h : e
        h = h.deep_stringify_keys
        cards = h["cards"].is_a?(Array) ? h["cards"].first(4).map { |c| Integer(c, exception: false) || 0 } : []
        t_ms = Integer(h["t_ms"], exception: false)
        {
          "type" => h["type"],
          "cards" => cards,
          "t_ms" => t_ms.nil? ? -1 : t_ms
        }
      end
    end
  end
end
