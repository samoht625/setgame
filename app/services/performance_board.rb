# frozen_string_literal: true

# The top players across many days of the Puzzle and the Daily Deal, for /stats.
#
# Each finish scores the share of that day's other finishers it beat: 100 for
# first, 0 for last, and 50 on average over any day's field, however big. A
# player's score is the average of those. The combined board averages a
# player's Puzzle score and Daily Deal score, so each game counts half.
#
# Only closed days count, whose standings are final.
#
# One person often plays under many player ids (a browser that drops its
# cookie gets a new one each visit), so ids are grouped. Ids tied to an
# account count as that account's player. Ids tied to none join whoever goes
# by the same public name, ignoring case. Unnamed ids stay on their own. A
# group keeps only its best finish of each game each day.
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

  CACHE_KEY = "performance_board/v2"
  CACHE_FOR = 5.minutes

  Result = Struct.new(:kind, :date, :score, :won)

  # The boards as one viewer sees them: the top rows, the viewer's own row
  # marked (and added below when it falls outside the top), and how far the
  # viewer is from qualifying. No player ids.
  def self.for_viewer(player_id, now = Time.current)
    through = DailyPuzzle.last_closed_date(now)
    data = Rails.cache.fetch("#{CACHE_KEY}/#{through.iso8601}", expires_in: CACHE_FOR) { new(through).compute }
    group = player_id && data[:groups][player_id]
    data[:boards].transform_values do |by_mode|
      by_mode.transform_values { |board| view(board, group) }
    end
  end

  # What two spellings of one name share; nil for no name, or for someone
  # who calls themselves "Anonymous".
  def self.name_key(name)
    key = PlayerName.sanitize(name)&.downcase
    key unless key == "anonymous"
  end

  def self.view(board, group)
    rows = board[:rows]
    shown = rows.first(TOP)
    mine = group && rows.find { |row| row[:group] == group }
    shown += [mine] if mine && mine[:rank] > TOP
    {
      total: rows.length,
      rows: shown.map { |row| row.except(:group).merge(mine: row.equal?(mine)) },
      needed: (group && board[:needed][group]) || nil
    }
  end
  private_class_method :view

  def initialize(through)
    @through = through
  end

  # { boards: { window => { mode => { rows:, needed: } } }, groups: { player_id => group } }
  def compute
    accounts, links = account_links
    owner = ->(id) { links.fetch(id, id) }
    finishes = KINDS.to_h { |kind| [kind, finishes(kind)] }

    names = {}
    ids = Set.new
    finishes.each_value do |rows|
      rows.each do |_, id, name, at|
        ids << id
        remember(names, owner.(id), name, at)
      end
    end
    add_practice_names(names, ids.reject { |id| names.key?(owner.(id)) }, owner)

    groups, group_names = group_players(ids.map(&owner).uniq, names, accounts)

    results = Hash.new { |h, k| h[k] = [] }
    finishes.each { |kind, rows| score(kind, rows, results) { |id| groups[owner.(id)] } }

    boards = WINDOWS.to_h do |window, (_, days)|
      from = days && @through - (days - 1)
      scoped = results.transform_values { |list| from ? list.select { |r| r.date >= from } : list }
      scoped.reject! { |_, list| list.empty? }
      [window, MODES.to_h { |mode| [mode, board(mode, scoped, group_names)] }]
    end

    by_id = (ids.to_a | links.keys | accounts.to_a).to_h { |id| [id, groups[owner.(id)]] }.compact
    { boards: boards, groups: by_id }
  end

  private

  # The accounts' own player ids, and { other id => account's player id } for
  # ids merged into an account or on a device signed in to one.
  def account_links
    accounts = Account.pluck(:id, :player_id).to_h
    owned = accounts.values.to_set
    links = {}
    DeviceToken.where.not(account_id: nil).order(:updated_at).pluck(:player_id, :account_id).each do |id, account_id|
      links[id] = accounts[account_id] if accounts[account_id] && !owned.include?(id)
    end
    PlayerMerge.order(:created_at).pluck(:from_player_id, :account_id).each do |id, account_id|
      links[id] = accounts[account_id] if accounts[account_id] && !owned.include?(id)
    end
    [owned, links]
  end

  def remember(names, id, name, at)
    name = PlayerName.sanitize(name)
    names[id] = [name, at] if name && (names[id].nil? || at >= names[id][1])
  end

  # Each account is a group of its own. A player without one joins the group
  # of their name: an account's when one goes by it (the latest to play, if
  # several do). Returns { id => group } and { group => name }.
  def group_players(ids, names, accounts)
    groups = {}
    by_name = {}
    group_names = {}
    latest_first = ids.sort_by { |id| names[id] ? -names[id][1].to_f : 0 }
    linked, unlinked = latest_first.partition { |id| accounts.include?(id) }
    (linked + unlinked).each do |id|
      name = names[id]&.first
      key = self.class.name_key(name)
      group = (key && !accounts.include?(id) && by_name[key]) || id
      groups[id] = group
      by_name[key] ||= group if key
      group_names[group] ||= name
    end
    [groups, group_names]
  end

  def score(kind, rows, results)
    rows.group_by(&:first).each do |date, day|
      next if date > @through

      field = day.map { |_, id| yield id }.uniq
      next if field.length < MIN_FIELD

      others = field.length - 1
      field.each_with_index do |group, i|
        results[group] << Result.new(kind, date, (others - i) * 100.0 / others, i.zero?)
      end
    end
  end

  # [date, player_id, name, completed_at] of every finish since launch, open
  # days too (for the newest names), each day's in leaderboard order.
  def finishes(kind)
    from = kind == "puzzle" ? ClassicPuzzle::LAUNCH_DATE : DailyPuzzle.launch_date
    return [] unless from

    scope, column = if kind == "puzzle"
      [PuzzleRun.finished.where.not(elapsed_ms: nil), :puzzle_on]
    else
      [SoloScore.all, :daily_on]
    end
    scope.where(column => from..).order(column, :elapsed_ms, :completed_at, :id)
      .pluck(column, :player_id, :display_name, :completed_at)
  end

  # A player who only ever put a name on a Practice score goes by that one.
  def add_practice_names(names, player_ids, owner)
    return if player_ids.empty?

    SoloScore.regular.where(player_id: player_ids).where.not(display_name: [nil, ""])
      .pluck(:player_id, :display_name, :completed_at).each do |player_id, name, at|
        remember(names, owner.(player_id), name, at)
      end
  end

  def board(mode, results, names)
    kinds = mode == "combined" ? KINDS : [mode]
    rows = []
    needed = {}
    results.each do |group, list|
      by_kind = list.group_by(&:kind)
      mine = kinds.flat_map { |kind| by_kind.fetch(kind, []) }
      next if mine.empty?

      short = kinds.to_h { |kind| [kind, MIN_DAYS - by_kind.fetch(kind, []).length] }.select { |_, n| n.positive? }
      if short.any?
        needed[group] = short
        next
      end

      scores = kinds.to_h { |kind| [kind, average(by_kind[kind])] }
      rows << {
        group: group,
        name: names[group],
        score: (scores.values.sum / scores.length).round(1),
        scores: scores.transform_values { |s| s.round(1) },
        days: mine.map(&:date).uniq.length,
        wins: mine.count(&:won),
        form: form(mine)
      }
    end

    rows.sort_by! { |r| [-r[:score], -r[:days], -r[:wins], r[:name].to_s.downcase, r[:group]] }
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
