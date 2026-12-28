# frozen_string_literal: true

# The shared multiplayer table. Nothing is loaded until it is first used.
Rails.application.config.after_initialize do
  Object.const_set(:GAME_ENGINE, SharedGameEngine.new)
end
