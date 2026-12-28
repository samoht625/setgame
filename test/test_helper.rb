# frozen_string_literal: true

ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

# A real browser keeps the X-Player-Key the server hands it and sends it with
# its player id. Integration tests often switch players inside one cookie
# jar, so every simulated client sends its id's key unless the test opts out
# with "X-Player-Key" => nil (an impostor holding only a public id).
module SendsPlayerKey
  def process(method, path, params: nil, headers: nil, **rest)
    if headers&.key?("X-Player-Id") && !headers.key?("X-Player-Key")
      headers = headers.merge("X-Player-Key" => PlayerKey.for(headers["X-Player-Id"]))
    elsif headers&.key?("X-Player-Key") && headers["X-Player-Key"].nil?
      headers = headers.except("X-Player-Key")
    end
    super(method, path, params: params, headers: headers, **rest)
  end
end
ActionDispatch::Integration::Session.prepend(SendsPlayerKey)

module ActiveSupport
  class TestCase
    # SQLite + WAL: keep tests in a single process to avoid lock contention.
    parallelize(workers: 1)

    setup do
      RateLimit.reset!
      DailyStanding.reset_closed_days!
      DailyPuzzle.reset_launch_date!
      SoloGame.reset_expire_stale_throttle!
    end

    # Plays the whole deal with the server-side simulator, claiming the first
    # available set each turn, and returns the claim events a client would send.
    def play_to_completion(seed)
      sim = SoloReplay::Simulator.new(seed)
      events = []
      t_ms = 0
      100.times do
        break if sim.finished?

        set = sim.board.combination(3).find { |a, b, c| Rules.is_set?(a, b, c) }
        flunk "no set found on board during replay" unless set

        t_ms += 1_500
        set.sort!
        sim.apply_claim!(set)
        events << { type: "claim", cards: set, t_ms: t_ms }
      end
      assert sim.finished?, "simulated game should reach round_over"
      events
    end
  end
end
