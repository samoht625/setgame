# frozen_string_literal: true

require "test_helper"

class PushReminderTest < ActiveSupport::TestCase
  # 8:00 AM Pacific on Nov 10, 2026 (PST = UTC-8 => 16:00 UTC).
  EIGHT_AM_PT = Time.utc(2026, 11, 10, 16, 0)
  # 12:15 AM Pacific on Nov 10, 2026 (08:15 UTC).
  EMAIL_SEND_PT = Time.utc(2026, 11, 10, 8, 15)
  YESTERDAY = Date.new(2026, 11, 9)
  TODAY = Date.new(2026, 11, 10)

  setup do
    ApnsClient.deliveries.clear
    ApnsClient.reset_jwt_cache!
    ResendMail.deliveries.clear
  end

  test "sends rich push payload for yesterday's puzzle finishers and dedupes once per puzzle day" do
    account = travel_to(EMAIL_SEND_PT - 30.days) do
      Account.create!(email: "push@example.com", player_id: SecureRandom.uuid, reminder_enabled: true)
    end
    device = DeviceToken.create!(
      player_id: account.player_id,
      account: account,
      token: "1" * 64,
      environment: "production",
      reminder_minutes: 480,
      time_zone: "America/Los_Angeles"
    )

    # Yesterday's finishers: 1 faster, account 2nd of 3 with a 2-day streak.
    finish_puzzle(YESTERDAY - 1.day, player_id: account.player_id, elapsed_ms: 50_000)
    finish_puzzle(YESTERDAY, player_id: SecureRandom.uuid, elapsed_ms: 25_000)
    finish_puzzle(YESTERDAY, player_id: account.player_id, elapsed_ms: 40_000)
    finish_puzzle(YESTERDAY, player_id: SecureRandom.uuid, elapsed_ms: 60_000)

    # Before 8:00 AM PT: not due yet.
    assert_empty PushReminder.run!(now: EIGHT_AM_PT - 1.minute)
    assert_empty ApnsClient.deliveries

    # At 8:00 AM PT: sends rich payload.
    counts = PushReminder.run!(now: EIGHT_AM_PT)
    assert_equal({ sent: 1 }, counts)
    assert_equal TODAY, device.reload.last_notified_on

    delivery = ApnsClient.deliveries.sole
    assert_equal ApnsClient::PRODUCTION_HOST, delivery[:host]
    payload = delivery[:payload]
    assert_equal "Set Daily", payload.dig(:aps, :alert, :title)
    assert_equal "Yesterday's Set Puzzle: #2 of 3 · 2-day streak. Today's puzzle is ready!",
                 payload.dig(:aps, :alert, :body)
    assert_equal "setdaily://puzzle", payload[:deep_link]
    assert_equal ClassicPuzzle.new(TODAY).number, payload[:puzzle_number]

    # Repeated runs the same day do not re-push (deduped by last_notified_on).
    assert_empty PushReminder.run!(now: EIGHT_AM_PT + 15.minutes)
    assert_equal 1, ApnsClient.deliveries.length
  end

  test "works for anonymous iOS devices with default payload when yesterday was not played" do
    anon_id = SecureRandom.uuid
    device = DeviceToken.create!(
      player_id: anon_id,
      token: "2" * 64,
      environment: "sandbox",
      reminder_minutes: 480,
      time_zone: "America/Los_Angeles"
    )

    counts = PushReminder.run!(now: EIGHT_AM_PT)
    assert_equal({ sent: 1 }, counts)
    assert_equal TODAY, device.reload.last_notified_on

    delivery = ApnsClient.deliveries.sole
    assert_equal ApnsClient::SANDBOX_HOST, delivery[:host]
    assert_equal "Today's Set Daily ##{ClassicPuzzle.new(TODAY).number} is ready!",
                 delivery.dig(:payload, :aps, :alert, :body)
    assert_equal "setdaily://puzzle", delivery.dig(:payload, :deep_link)
  end

  test "skips pushing when today's Classic Puzzle was already completed before reminder time" do
    player_id = SecureRandom.uuid
    DeviceToken.create!(player_id: player_id, token: "3" * 64, reminder_minutes: 480, time_zone: "America/Los_Angeles")
    finish_puzzle(TODAY, player_id: player_id, elapsed_ms: 35_000, completed_at: EIGHT_AM_PT - 30.minutes)

    assert_empty PushReminder.run!(now: EIGHT_AM_PT)
    assert_empty ApnsClient.deliveries
  end

  test "enabling and sending push reminders does NOT suppress 12:15 AM PT email reminders" do
    account = travel_to(EMAIL_SEND_PT - 30.days) do
      Account.create!(email: "both@example.com", player_id: SecureRandom.uuid, reminder_enabled: true)
    end
    DeviceToken.create!(
      player_id: account.player_id,
      account: account,
      token: "4" * 64,
      push_enabled: true,
      reminder_minutes: 480,
      time_zone: "America/Los_Angeles"
    )
    finish_puzzle(YESTERDAY, player_id: account.player_id, elapsed_ms: 45_000)

    # 12:15 AM PT email still sends normally.
    email_counts = Reminder.run!(now: EMAIL_SEND_PT, pause: 0)
    assert_equal({ sent: 1 }, email_counts)
    assert_equal 1, ResendMail.deliveries.length
    assert account.reload.reminder_enabled?

    # 8:00 AM PT push also sends independently.
    push_counts = PushReminder.run!(now: EIGHT_AM_PT)
    assert_equal({ sent: 1 }, push_counts)
    assert_equal 1, ApnsClient.deliveries.length
    assert account.reload.reminder_enabled?
  end

  test "ApnsClient builds valid ES256 JWT and marks device disabled_at on 410 Unregistered" do
    ec_key = OpenSSL::PKey::EC.generate("prime256v1")
    pem = ec_key.to_pem

    jwt = ApnsClient.build_jwt(key_id: "KEYID12345", team_id: "TEAMID6789", pem: pem, issued_at: EIGHT_AM_PT)
    header_b64, claims_b64, sig_b64 = jwt.split(".")
    header = JSON.parse(Base64.urlsafe_decode64(header_b64))
    claims = JSON.parse(Base64.urlsafe_decode64(claims_b64))
    assert_equal({ "alg" => "ES256", "kid" => "KEYID12345" }, header)
    assert_equal({ "iss" => "TEAMID6789", "iat" => EIGHT_AM_PT.to_i }, claims)

    # Verify the raw 64-byte IEEE P1363 ES256 signature against the EC public key.
    raw_sig = Base64.urlsafe_decode64(sig_b64)
    assert_equal 64, raw_sig.bytesize
    r = OpenSSL::BN.new(raw_sig[0, 32], 2)
    s = OpenSSL::BN.new(raw_sig[32, 32], 2)
    der_sig = OpenSSL::ASN1::Sequence.new([ OpenSSL::ASN1::Integer.new(r), OpenSSL::ASN1::Integer.new(s) ]).to_der
    assert ec_key.verify("SHA256", der_sig, "#{header_b64}.#{claims_b64}")

    # Test 410 Unregistered disables the device token via injected HTTP/2 client.
    device = DeviceToken.create!(player_id: SecureRandom.uuid, token: "5" * 64, environment: "sandbox")
    captured = {}
    fake_response = Struct.new(:status, :headers, :body).new(410, {}, '{"reason":"Unregistered"}')
    fake_client = Object.new
    fake_client.define_singleton_method(:post) do |url, headers:, body:|
      captured[:url] = url
      captured[:headers] = headers
      captured[:body] = body
      fake_response
    end

    with_env("APNS_KEY_ID" => "KEYID12345", "APNS_TEAM_ID" => "TEAMID6789", "APNS_PRIVATE_KEY" => pem) do
      result = ApnsClient.deliver(device_token: device, payload: { aps: { alert: "hi" } }, http_client: fake_client, now: EIGHT_AM_PT)
      refute result.ok?
      assert result.unregistered?
      assert_equal 410, result.status
      assert_equal "https://api.sandbox.push.apple.com/3/device/#{'5' * 64}", captured[:url]
      assert_equal "app.setdaily.ios", captured[:headers]["apns-topic"]
      assert_match(/\Abearer [A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+\z/, captured[:headers]["authorization"])
      assert device.reload.disabled_at.present?
    end
  end

  private

  def finish_puzzle(date, player_id:, elapsed_ms:, completed_at: nil)
    started = date.in_time_zone(DailyPuzzle::TIME_ZONE) + 12.hours
    finished_at = completed_at || (started + (elapsed_ms / 1000.0).seconds)
    PuzzleRun.create!(
      id: SecureRandom.uuid,
      player_id: player_id,
      puzzle_on: date,
      cards: ClassicPuzzle.new(date).cards,
      started_at: started,
      completed_at: finished_at,
      elapsed_ms: elapsed_ms
    )
  end

  def with_env(vars)
    previous = vars.keys.index_with { |k| ENV[k] }
    vars.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
    yield
  ensure
    previous.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
  end
end
