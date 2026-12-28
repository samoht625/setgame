# frozen_string_literal: true

# Site-wide values that must outlive the rows they were first read from.
class SiteSetting < ApplicationRecord
  def self.get(key)
    where(key: key).pick(:value)
  end

  # Keeps the first value written for a key.
  def self.pin(key, value)
    insert({ key: key, value: value.to_s }, unique_by: :key)
    get(key)
  end
end
