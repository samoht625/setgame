# frozen_string_literal: true

module Api
  # What this player did on closed days, for the archive: their ranked
  # results from the days themselves. Read-only. A practice run of an
  # archived day is played and kept in the browser and never sent anywhere.
  #
  # The website's pages carry each day's Easy / Medium / Hard rating in their
  # HTML. The iOS app has no page to read it from, so it asks with stats=1 and
  # gets each closed day's public times (DailyStanding) alongside.
  class ArchiveController < BaseController
    # The days on one page of /archive that this player finished when they
    # were live, by game and day number, each with their time. The page's
    # HTML is the same for everyone; its script marks the played days from this.
    def index
      index = DailyArchive::Index.new(DailyArchive.all)
      page = index.page_number(params[:page])
      return render json: { error: "not_found" }, status: :not_found unless page

      rows = index.rows(page)
      times = played_times(rows)
      body = { page: page }
      body.merge!(pages: index.pages, rows: rated_rows(rows, times)) if with_stats?
      render json: body.merge(played_on(rows, times))
    end

    def show
      day = ArchivedDay.find(params[:kind], params[:number])
      return render json: { error: "not_found" }, status: :not_found unless day

      body = { kind: day.kind, number: day.number, date: day.date.iso8601, result: day.result_for(current_player_id) }
      body[:stats] = DailyStanding.serialize_distribution(day.distribution) if with_stats?
      body.merge!(details(day)) if params[:details] == "1"
      render json: body
    end

    private

    def with_stats?
      params[:stats] == "1"
    end

    # What the day's page shows everyone: its board (and a Daily Deal's seed),
    # the solution and the final leaderboard. The iOS app asks with details=1.
    def details(day)
      {
        cards: day.board, seed: day.seed, sets: day.sets, total: day.total,
        leaderboard: day.leaderboard.map(&:to_h)
      }
    end

    # This player's best ranked time on each of these rows' dates, by game.
    def played_times(rows)
      dates = rows.map(&:date)
      {
        "daily" => SoloScore.where(player_id: current_player_id, daily_on: dates).group(:daily_on).minimum(:elapsed_ms),
        "puzzle" => PuzzleRun.finished.where(player_id: current_player_id, puzzle_on: dates).group(:puzzle_on).minimum(:elapsed_ms)
      }.transform_values { |by_date| by_date.transform_keys(&:to_date) }
    end

    def played_on(rows, times)
      DailyArchive::KINDS.to_h do |kind|
        played = rows.filter_map do |row|
          day = row.days[kind]
          elapsed_ms = day && times.fetch(kind)[day.date]
          [day.number.to_s, { elapsed_ms: elapsed_ms }] if elapsed_ms
        end
        [kind, played.to_h]
      end
    end

    # The page's dates, newest first: each game's day with its rating and times
    # (nil under DailyStanding::MIN_MEDIAN_COUNT finishers) and this player's time.
    def rated_rows(rows, times)
      dates = rows.map(&:date)
      stats = DailyArchive::KINDS.index_with { |kind| DailyStanding.day_stats(kind, dates) }
      rows.map do |row|
        days = DailyArchive::KINDS.index_with do |kind|
          day = row.days[kind]
          next unless day

          {
            kind: kind, number: day.number, date: day.date.iso8601,
            stats: DailyStanding.serialize_distribution(stats.fetch(kind)[day.date]),
            played_elapsed_ms: times.fetch(kind)[day.date]
          }
        end
        { date: row.date.iso8601 }.merge(days)
      end
    end
  end
end
