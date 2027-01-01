# frozen_string_literal: true

# The top players across many days of the Puzzle and the Daily Deal, for /stats.
#
# Each finish scores the share of that day's other finishers it beat: 100 for
# first, 0 for last, and 50 on average over any day's field, however big. A
# player's score is the average of those. The combined board averages a
# player's Puzzle score and Daily Deal score, so each game counts half.
#
# Only closed days count, whose standings are final. Players are told apart by
# player id, as on each day's leaderboard, and shown by the latest public name
# they chose.
class PerformanceBoard
  KINDS = DailyArchive::KINDS
  MODES = ["combined", *KINDS].freeze
  MODE_NAMES = { "combined" => "Combined", **DailyArchive::NAMES }.freeze
  # window => [label, days back from the last closed day (nil: all of them)]
  WINDOWS = { "recent" => ["Last 30 days", 30], "all" => ["All time", nil] }.freeze
  TOP = 10
  # Finishes of a game a player needs in the window before they are ranked.
  MIN_DAYS = 5
  # A day with fewer finishers says too little about anyone's place.
  MIN_FIELD = DailyStanding::MIN_MEDIAN_COUNT
  FORM = 10

  CACHE_KEY = "performance_board/v1"
  CACHE_FOR = 5.minutes

  Result = Struct.new(:kind, :date, :score, :won)

  # The boards as one viewer sees them: the top rows, the viewer's own row
  # marked (and added below when it falls outside the top), and how far the
  # viewer is from qualifying. No player ids.
  def self.for_viewer(player_id, now = Time.current)
    through = DailyPuzzle.last_closed_date(now)
    boards = Rails.cache.fetch("#{CACHE_KEY}/#{through.iso8601}", expires_in: CACHE_FOR) { new(through).compute }
    boards.transform_values do |by_mode|
      by_mode.transform_values { |board| view(board, player_id) }
    end
  end

  def self.view(board, player_id)
    rows = board[:rows]
    shown = rows.first(TOP)
    mine = player_id && rows.find { |row| row[:player_id] == player_id }
    shown += [mine] if mine && mine[:rank] > TOP
    {
      total: rows.length,
      rows: shown.map { |row| row.except(:player_id).merge(mine: row.equal?(mine)) },
      needed: (player_id && board[:needed][player_id]) || nil
    }
  end
  private_class_method :view

  def initialize(through)
    @through = through
  end

  # { window => { mode => { rows:, needed: } } }
  def compute
    names = {}
    results = Hash.new { |h, k| h[k] = [] }
    KINDS.each { |kind| collect(kind, names, results) }
    add_practice_names(names, results.keys - names.keys)

    WINDOWS.to_h do |window, (_, days)|
      from = days && @through - (days - 1)
      scoped = results.transform_values { |list| from ? list.select { |r| r.date >= from } : list }
      scoped.reject! { |_, list| list.empty? }
      [window, MODES.to_h { |mode| [mode, board(mode, scoped, names)] }]
    end
  end

  private

  def collect(kind, names, results)
    archive = DailyArchive.new(kind, launch: kind == "puzzle" ? ClassicPuzzle::LAUNCH_DATE : DailyPuzzle.launch_date,
                                     last_closed: @through)
    return if archive.empty?

    rows = finishes(kind, archive.launch)
    rows.each do |_, player_id, name, at|
      name = PlayerName.sanitize(name)
      names[player_id] = [name, at] if name && (names[player_id].nil? || at >= names[player_id][1])
    end

    rows.group_by(&:first).each do |date, field|
      next if date > @through || field.length < MIN_FIELD

      others = field.length - 1
      field.each_with_index do |(_, player_id), i|
        results[player_id] << Result.new(kind, date, (others - i) * 100.0 / others, i.zero?)
      end
    end
  end

  # [date, player_id, name, completed_at] of every finish since launch, open
  # days too (for the newest names), each day's in leaderboard order.
  def finishes(kind, from)
    scope, column = if kind == "puzzle"
      [PuzzleRun.finished.where.not(elapsed_ms: nil), :puzzle_on]
    else
      [SoloScore.all, :daily_on]
    end
    scope.where(column => from..).order(column, :elapsed_ms, :completed_at, :id)
      .pluck(column, :player_id, :display_name, :completed_at)
  end

  # A player who only ever put a name on a Practice score goes by that one.
  def add_practice_names(names, player_ids)
    return if player_ids.empty?

    SoloScore.regular.where(player_id: player_ids).where.not(display_name: [nil, ""])
      .order(:completed_at).pluck(:player_id, :display_name, :completed_at).each do |player_id, name, at|
        name = PlayerName.sanitize(name)
        names[player_id] = [name, at] if name
      end
  end

  def board(mode, results, names)
    kinds = mode == "combined" ? KINDS : [mode]
    rows = []
    needed = {}
    results.each do |player_id, list|
      by_kind = list.group_by(&:kind)
      mine = kinds.flat_map { |kind| by_kind.fetch(kind, []) }
      next if mine.empty?

      short = kinds.to_h { |kind| [kind, MIN_DAYS - by_kind.fetch(kind, []).length] }.select { |_, n| n.positive? }
      if short.any?
        needed[player_id] = short
        next
      end

      scores = kinds.to_h { |kind| [kind, average(by_kind[kind])] }
      rows << {
        player_id: player_id,
        name: names[player_id]&.first,
        score: (scores.values.sum / scores.length).round(1),
        scores: scores.transform_values { |s| s.round(1) },
        days: mine.map(&:date).uniq.length,
        wins: mine.count(&:won),
        form: form(mine)
      }
    end

    rows.sort_by! { |r| [-r[:score], -r[:days], -r[:wins], r[:name].to_s.downcase, r[:player_id]] }
    rows.each_with_index { |r, i| r[:rank] = i + 1 }
    { rows: rows, needed: needed }
  end

  # The latest days played, oldest first; a day with both games averages them.
  def form(list)
    list.group_by(&:date).sort_by(&:first).last(FORM).map { |date, day| [date, average(day).round] }
  end

  def average(list)
    list.sum(&:score) / list.length
  end
end
