# frozen_string_literal: true

class StatsController < ApplicationController
  include CurrentAccount
  include KnownPlayer

  layout "stats"
  before_action :load_known_player

  def show
    @stats = SetStats.cached
    @performance = PerformanceBoard.for_viewer(@known_player_new ? nil : @known_player_id)
  end
end
