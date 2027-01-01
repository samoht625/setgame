# frozen_string_literal: true

module StatsHelper
  INKS = [%w[red #ea1c2d], %w[purple #613394], %w[green #009b4d]].freeze
  SHAPES = %w[squiggle diamond oval].freeze
  SPACING = [66, 72, 72].freeze

  # One card as an SVG, drawn with the shapes in shared/_card_symbols.
  def set_card_svg(id, css: "c")
    a = Rules.card_attributes(id)
    name, ink = INKS[a[:color]]
    symbol = "#st-#{SHAPES[a[:shape]]}#{'-striped' if a[:shading] == 1}"
    n = a[:number]
    uses = (0..n).map do |i|
      tag.use(href: symbol, transform: "translate(#{129 + (i - n / 2.0) * SPACING[a[:shape]]} 83.5)")
    end
    tag.svg(safe_join(uses), class: css, viewBox: "0 0 258 167", fill: a[:shading].zero? ? ink : "none", stroke: ink,
      "stroke-width": [6, 4.5, 6][a[:shading]], "stroke-linejoin": "round", role: "img",
      "aria-label": "#{n + 1} #{%w[solid striped open][a[:shading]]} #{name} #{SHAPES[a[:shape]]}#{n.zero? ? '' : 's'}")
  end

  def set_cards(cards)
    tag.span(safe_join(Rules.order_set_cards(cards).map { |c| set_card_svg(c) }), class: "set")
  end

  def secs(ms)
    return "–" unless ms
    ms < 60_000 ? format("%.1fs", ms / 1000.0) : format("%d:%02d", ms / 60_000, (ms / 1000) % 60)
  end

  # A whole number with thousands separators.
  def num(n)
    number_with_delimiter(n)
  end

  # Hover text for one day of the stacked games chart: total, then the split.
  def games_played_tip(day, today:)
    when_label = today ? "Today" : day[:date].strftime("%a, %b %-d")
    total = day[:games]
    head = "#{when_label} · #{total} #{total == 1 ? "game" : "games"}"
    parts = [["practice", day[:practice]], ["daily deal", day[:daily]], ["puzzle", day[:puzzle]]].filter_map do |name, n|
      "#{n} #{name}" unless n.zero?
    end
    parts.empty? ? head : "#{head} · #{parts.join(", ")}"
  end

  # A count in a table cell, quieter when it is zero.
  def count_cell(n)
    n.zero? ? tag.span("0", class: "nil") : num(n)
  end

  # A best time in a table cell; a dash (read out as "none") when there isn't one.
  def time_cell(ms)
    return secs(ms) if ms

    tag.span("–", class: "nil", "aria-hidden": true) + tag.span("none", class: "sr")
  end

  # A share of the field beaten, as the top players table prints it.
  def beaten(score)
    "#{format("%.1f", score)}%"
  end

  # The window and game the top players table opens on: the first with anyone ranked.
  def performance_default(boards)
    PerformanceBoard::WINDOWS.each_key do |window|
      mode = PerformanceBoard::MODES.find { |m| boards[window][m][:total].positive? }
      return [window, mode] if mode
    end
    [PerformanceBoard::WINDOWS.keys.first, PerformanceBoard::MODES.first]
  end

  # What it takes to be ranked on one board.
  def performance_rule(window, mode)
    min = PerformanceBoard::MIN_DAYS
    span = window == "recent" ? " in the last 30 days" : ""
    if mode == "combined"
      "Half Puzzle, half Daily Deal. Players need #{min} days of each#{span}."
    else
      "Players need #{min} days of the #{PerformanceBoard::MODE_NAMES[mode]}#{span}."
    end
  end

  # How far the viewer is from being ranked on one board.
  def performance_needed(needed)
    parts = needed.map { |kind, n| "#{n} more #{n == 1 ? "day" : "days"} of the #{PerformanceBoard::MODE_NAMES[kind]}" }
    "Finish #{parts.to_sentence(two_words_connector: " and ")} to join this board."
  end

  # A player's latest days as small bars, oldest first.
  def performance_form(form)
    bars = form.map do |date, score|
      tag.i(style: "height:#{[score, 8].max}%", title: "#{date.strftime("%a, %b %-d")} · beat #{score}%")
    end
    label = "Last #{pluralize(form.length, "day")} played, oldest first: #{form.map { |_, s| "#{s}%" }.join(", ")}"
    tag.span(safe_join(bars), class: "perf-bars", role: "img", "aria-label": label)
  end

  # "least–most×" finds per set, or one number when they are the same.
  def finds_range(spread)
    lo = spread[:min][:n]
    hi = spread[:max][:n]
    lo == hi ? "#{num(lo)}×" : "#{num(lo)}–#{num(hi)}×"
  end
end
