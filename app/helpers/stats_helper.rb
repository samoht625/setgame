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

  # "least–most×" finds per set, or one number when they are the same.
  def finds_range(spread)
    lo = spread[:min][:n]
    hi = spread[:max][:n]
    lo == hi ? "#{num(lo)}×" : "#{num(lo)}–#{num(hi)}×"
  end
end
