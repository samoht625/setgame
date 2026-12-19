# frozen_string_literal: true

module ArchiveHelper
  CARD_FRAME = "overflow-hidden rounded-xl border border-neutral-200 bg-white dark:border-neutral-500/50 dark:bg-[#f1f0ec]"
  MINI_CARD_FRAME = "min-w-0 flex-1 overflow-hidden rounded-md border border-neutral-200 bg-white dark:border-neutral-500/50 dark:bg-[#f1f0ec]"
  RANK_BADGES = [
    "bg-amber-100 text-amber-700 dark:bg-amber-900/60 dark:text-amber-300",
    "bg-neutral-200 text-neutral-600 dark:bg-neutral-700 dark:text-neutral-300",
    "bg-orange-100 text-orange-700 dark:bg-orange-900/60 dark:text-orange-300"
  ].freeze
  DIFFICULTY_STYLES = {
    "easy" => "bg-emerald-100/80 text-emerald-800 ring-emerald-600/20 dark:bg-emerald-900/50 dark:text-emerald-200 dark:ring-emerald-400/30",
    "medium" => "bg-amber-100/80 text-amber-900 ring-amber-600/20 dark:bg-amber-900/50 dark:text-amber-200 dark:ring-amber-400/30",
    "hard" => "bg-rose-100/80 text-rose-800 ring-rose-600/20 dark:bg-rose-900/50 dark:text-rose-200 dark:ring-rose-400/30"
  }.freeze

  # "1:05", like formatTime in the game.
  def archive_time(ms)
    seconds = ms.to_i / 1000
    format("%d:%02d", seconds / 60, seconds % 60)
  end

  # "Saturday, November 14, 2026"
  def archive_long_date(date)
    date.strftime("%A, %B %-d, %Y")
  end

  # "Nov 14, 2026"
  def archive_short_date(date)
    date.strftime("%b %-d, %Y")
  end

  # A card on the board, framed like the game's.
  def archive_card(id)
    tag.li(set_card_svg(id, css: "block h-auto w-full"), class: CARD_FRAME)
  end

  # Three small cards side by side: one set.
  def archive_set(cards)
    safe_join(cards.map { |id| tag.span(set_card_svg(id, css: "block h-auto w-full"), class: MINI_CARD_FRAME) })
  end

  def archive_rank_badge(rank)
    RANK_BADGES[rank - 1] || "text-neutral-600 dark:text-neutral-300"
  end

  # "17 players finished it; the fastest took 0:42."
  def archive_summary(day)
    return "Nobody finished it that day." if day.total.zero?

    "#{pluralize(day.total, 'player')} finished it; the fastest took #{archive_time(day.best_ms)}."
  end

  def archive_difficulty_badge(stats, kind:, link_child: false)
    return unless stats&.rated?

    label = stats.difficulty.capitalize
    tone = DIFFICULTY_STYLES.fetch(stats.difficulty)
    classes = "inline-flex cursor-help items-center rounded-full px-1.5 py-px text-[10px] font-semibold leading-4 tracking-wide ring-1 ring-inset transition-opacity hover:opacity-90 focus:outline-none focus-visible:ring-2 focus-visible:ring-neutral-400 #{tone}"
    summary = archive_distribution_title(stats, label: label)
    data = {
      difficulty_badge: stats.difficulty,
      kind: kind.to_s,
      count: stats.count,
      best_ms: stats.best_ms,
      median_ms: stats.median_ms,
      p25_ms: stats.p25_ms,
      p75_ms: stats.p75_ms
    }.compact

    if link_child
      tag.span(label, role: "button", tabindex: 0, class: classes, title: summary, aria: { label: "#{label} difficulty. #{summary}", expanded: false }, data: data)
    else
      tag.button(label, type: "button", class: classes, title: summary, aria: { label: "#{label} difficulty. #{summary}", expanded: false }, data: data)
    end
  end

  def archive_distribution_title(stats, label: nil)
    return unless stats&.show_median?

    parts = [label, "Best #{archive_time(stats.best_ms)}", "Median #{archive_time(stats.median_ms)}"]
    parts << "Q1–Q3 #{archive_time(stats.p25_ms)}–#{archive_time(stats.p75_ms)}" if stats.show_quartiles?
    parts << pluralize(stats.count, "finisher")
    parts.compact.join(" · ")
  end

  def archive_day_description(day)
    intro = if day.puzzle?
      "#{day.title}, the daily Set puzzle for #{archive_long_date(day.date)}: the 12-card board, all 6 sets and the day's leaderboard."
    else
      "#{day.title}, the Set Daily Deal for #{archive_long_date(day.date)}: the opening board, its sets and the day's leaderboard."
    end
    "#{intro} #{archive_summary(day)} Play it again as practice."
  end
end
