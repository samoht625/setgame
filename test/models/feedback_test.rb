# frozen_string_literal: true

require "test_helper"

class FeedbackTest < ActiveSupport::TestCase
  test "trims message and normalizes line endings" do
    feedback = Feedback.create!(
      message: "  Love the daily puzzle!\r\nMore stats please.  ",
      contact: "  player@example.com  ",
      player_id: SecureRandom.uuid,
      path: "/daily?share=abc#top",
      mode: "DAILY"
    )

    assert_equal "Love the daily puzzle!\nMore stats please.", feedback.message
    assert_equal "player@example.com", feedback.contact
    assert_equal "/daily", feedback.path
    assert_equal "daily", feedback.mode
    assert feedback.created_at.present?
    assert feedback.updated_at.present?
  end

  test "validates message length bounds after trimming" do
    too_short = Feedback.new(message: "  hi  ")
    refute too_short.valid?
    assert too_short.errors.added?(:message, :too_short, count: Feedback::MIN_MESSAGE_LENGTH)

    blank = Feedback.new(message: "   \n\t  ")
    refute blank.valid?
    assert blank.errors.added?(:message, :blank)

    too_long = Feedback.new(message: "a" * (Feedback::MAX_MESSAGE_LENGTH + 1))
    refute too_long.valid?
    assert too_long.errors.added?(:message, :too_long, count: Feedback::MAX_MESSAGE_LENGTH)

    at_bounds = Feedback.new(message: "a" * Feedback::MIN_MESSAGE_LENGTH)
    assert at_bounds.valid?
  end

  test "allows blank optional contact and rejects overly long contact" do
    feedback = Feedback.create!(message: "Nice clean layout", contact: "   ")
    assert_nil feedback.contact

    too_long = Feedback.new(message: "Nice clean layout", contact: "a" * (Feedback::MAX_CONTACT_LENGTH + 1))
    refute too_long.valid?
    assert too_long.errors.added?(:contact, :too_long, count: Feedback::MAX_CONTACT_LENGTH)
  end

  test "sanitizes path, mode, and player_id" do
    feedback = Feedback.create!(
      message: "Checking context sanitization",
      player_id: "not-a-uuid",
      path: "https://evil.example/daily",
      mode: "unknown-mode"
    )

    assert_nil feedback.player_id
    assert_nil feedback.path
    assert_nil feedback.mode

    protocol_relative = Feedback.create!(message: "Protocol relative", path: "//evil.example")
    assert_nil protocol_relative.path
  end
end
