# frozen_string_literal: true

# The name a player shows on leaderboards: 1–20 letters, digits, spaces,
# underscores or hyphens. Anything else (HTML, emoji, punctuation) and
# offensive names are refused.
module PlayerName
  MAX_LENGTH = 20
  PATTERN = /\A[\p{L}\p{Nd} _\-]+\z/u

  # Refused anywhere in a name, once spaces, separators and digit look-alikes are folded.
  BLOCKED_PARTS = %w[
    fuck shit bitch asshole bastard whore slut dickhead nigger nigga faggot
    tranny wetback hitler rapist pedophile
  ].freeze
  # Refused only as a whole word, since they hide inside ordinary names.
  BLOCKED_WORDS = %w[ass cock cunt dick fag kike nazi piss porn rape retard sex spic twat wank].freeze
  LOOKALIKES = { "0" => "o", "1" => "i", "3" => "e", "4" => "a", "5" => "s", "7" => "t", "8" => "b" }.freeze

  # The cleaned name, or nil when it's blank or not allowed.
  def self.sanitize(raw)
    name = raw.to_s.strip.squeeze(" ")
    return nil if name.empty? || name.length > MAX_LENGTH
    return nil unless name.match?(PATTERN)
    return nil if offensive?(name)

    name
  end

  def self.offensive?(name)
    folded = name.downcase.gsub(/[0134578]/, LOOKALIKES)
    joined = folded.gsub(/[ _\-]/, "")
    return true if BLOCKED_PARTS.any? { |part| joined.include?(part) }

    words = name.gsub(/(\p{Ll})(\p{Lu})/, '\1 \2').downcase.gsub(/[0134578]/, LOOKALIKES).split(/[^a-z]+/)
    (words & BLOCKED_WORDS).any?
  end
end
