# frozen_string_literal: true

module Api
  class DailyController < BaseController
    after_action :record_player_source, only: :create

    def show
      render json: DailyStatus.for(current_player_id)
    end

    def done
      render json: { done: DailyStatus.done?(current_player_id) }
    end

    # Each player gets one try at the day's deal. An unfinished try is handed
    # back with its start time and saved claims, so a wiped browser resumes it.
    def create
      puzzle = DailyPuzzle.today
      game = puzzle.start_ranked_game(current_player_id) || puzzle.resumable_game(current_player_id)
      return render json: summary(puzzle).merge(error: "already_played"), status: :conflict unless game

      fresh = game.previously_new_record?
      render json: summary(puzzle).merge(
        seed: game.seed.to_i,
        rules_version: SoloGame::RULES_VERSION,
        game_id: game.id,
        started_at: game.started_at.iso8601(3),
        resumed: !fresh,
        events: fresh ? [] : SoloGame.replayable_claims(game.seed, SoloGame.sanitize_claims(game.events))
      ), status: fresh ? :created : :ok
    end

    # Puts a name on the player's own score for today, e.g. after finishing as
    # Anonymous. Player ids are public on the leaderboard, so the id alone isn't
    # proof of ownership: the request must also name the game the score came
    # from, which only the browser that played it was ever told.
    def name
      display_name = PlayerName.sanitize(params[:display_name])
      return render json: { error: "invalid_name" }, status: :unprocessable_entity unless display_name

      puzzle = DailyPuzzle.today
      score = SoloScore.find_by(
        solo_game_id: params[:game_id].to_s,
        player_id: current_player_id,
        daily_on: puzzle.date
      )
      return render json: { error: "not_found" }, status: :not_found unless score

      score.update!(display_name: display_name)
      render json: { ok: true, display_name: display_name }
    end

    # The player's run next to another finisher's from that day's leaderboard,
    # claim by claim. The claims solve the deal, so only players who have
    # finished it themselves get them, and only for runs already on the board.
    def compare
      puzzle = compare_puzzle
      return render json: { error: "invalid_date" }, status: :bad_request unless puzzle

      mine = puzzle.score_for(current_player_id)
      return render json: { error: "not_finished" }, status: :forbidden unless mine

      mine_claims = mine.claims
      other_id = params[:player_id].to_s
      theirs = puzzle.score_for(other_id) if other_id.present? && other_id != current_player_id
      their_claims = theirs&.claims
      their_rank = theirs && puzzle.rank_of(theirs)
      unless mine_claims && their_claims && their_rank <= DailyPuzzle::LEADERBOARD_SIZE
        return render json: { error: "not_found" }, status: :not_found
      end

      render json: summary(puzzle).merge(
        seed: puzzle.seed,
        me: serialize_run(mine, rank: puzzle.rank_of(mine), claims: mine_claims),
        them: serialize_run(theirs, rank: their_rank, claims: their_claims)
      )
    end

    private

    def summary(puzzle) = DailyStatus.summary(puzzle)

    # Today unless a date is asked for, so a card loaded before midnight still
    # compares against the day it shows. Never a day that hasn't started.
    def compare_puzzle
      today = DailyPuzzle.today
      return today if params[:date].blank?

      date = Date.iso8601(params[:date].to_s)
      DailyPuzzle.new(date) if date <= today.date
    rescue Date::Error
      nil
    end

    def serialize_run(score, rank:, claims:)
      {
        display_name: score.display_name,
        elapsed_ms: score.elapsed_ms,
        rank: rank,
        claims: claims
      }
    end
  end
end
