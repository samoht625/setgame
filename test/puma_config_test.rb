# frozen_string_literal: true

require "test_helper"
require "puma/configuration"

class PumaConfigTest < ActiveSupport::TestCase
  test "Puma stays in one process whatever WEB_CONCURRENCY says" do
    previous = ENV["WEB_CONCURRENCY"]
    ENV["WEB_CONCURRENCY"] = "1"
    config = Puma::Configuration.new({ config_files: [Rails.root.join("config/puma.rb").to_s] })
    config.clamp
    assert_equal 0, config.options[:workers]
  ensure
    ENV["WEB_CONCURRENCY"] = previous
  end
end
