# frozen_string_literal: true

# Keeps an expensive result in Rails.cache and serves the last one while a
# background thread works out the next, so no request waits on it once it
# has been computed. Puma warms these at boot (config/puma.rb).
module StaleCache
  KEEP_FOR = 1.day
  @refreshing = Set.new
  @lock = Mutex.new

  module_function

  def fetch(key, fresh_for:, &compute)
    entry = Rails.cache.read(key)
    return refresh(key, &compute) unless entry.is_a?(Hash) && entry.key?(:value)

    if Time.current - entry[:at] >= fresh_for
      return refresh(key, &compute) if Rails.env.test?

      refresh_later(key, &compute)
    end
    entry[:value]
  end

  def refresh(key)
    value = yield
    Rails.cache.write(key, { at: Time.current, value: value }, expires_in: KEEP_FOR)
    value
  end

  def refresh_later(key, &compute)
    started = @lock.synchronize { @refreshing.add?(key) }
    return unless started

    Thread.new do
      Rails.application.executor.wrap { refresh(key, &compute) }
    rescue StandardError => e
      Rails.logger.error "[StaleCache] #{key} refresh failed (#{e.class}: #{e.message})"
    ensure
      @lock.synchronize { @refreshing.delete(key) }
    end
  end

  def warm
    Thread.new do
      Rails.application.executor.wrap do
        ShareGrid.daily_medians
        SetStats.cached
      end
    rescue StandardError => e
      Rails.logger.error "[StaleCache] warm-up failed (#{e.class}: #{e.message})"
    end
  end
end
