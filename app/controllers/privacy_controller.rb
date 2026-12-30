# frozen_string_literal: true

class PrivacyController < ApplicationController
  include CurrentAccount
  include KnownPlayer

  layout "stats"
  before_action :load_known_player

  def show
  end

  def support
  end
end
