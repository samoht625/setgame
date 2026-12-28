# frozen_string_literal: true

# Two-card mode: the player picks two cards and the game picks the third.
# When that card isn't on the board the pair counts as a miss.
#
# It's a setting every player can switch (PlayerSetting). Until they do,
# it's on for the display names below, matched ignoring case and extra
# spaces, and off for everyone else. The names are in config/daily.json,
# which two_card_mode.ts reads too.
module TwoCardMode
  DEFAULT_ON_NAMES = DailyPuzzle::CONFIG.fetch("two_card_default_on_names").freeze

  THIRD_CARD_MISSING = DailyPuzzle::CONFIG.fetch("third_card_missing")

  # `choice` is the player's own setting: true, false, or nil when they haven't chosen.
  def self.enabled?(choice:, name:)
    choice.nil? ? default_on?(name) : choice
  end

  def self.default_on?(name)
    key = normalize(name)
    !key.empty? && DEFAULT_ON_NAMES.any? { |default| normalize(default) == key }
  end

  def self.normalize(name)
    name.to_s.strip.squeeze(" ").downcase
  end
end
