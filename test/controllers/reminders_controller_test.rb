# frozen_string_literal: true

require "test_helper"

class RemindersControllerTest < ActionDispatch::IntegrationTest
  setup do
    ResendMail.deliveries.clear
    @account = Account.create!(email: "rose@example.com", player_id: SecureRandom.uuid, reminder_enabled: true, reminder_minutes: 480)
  end

  test "the unsubscribe link asks nothing of a scanner and one POST turns emails off" do
    token = Reminder.unsubscribe_token(@account)
    get "/reminders/unsubscribe", params: { t: token }
    assert_response :success
    assert_select "form[action='/reminders/unsubscribe'] input[name='t'][value=?]", token
    assert @account.reload.reminder_enabled, "opening the page alone changes nothing"

    # What Gmail and others send for List-Unsubscribe-Post (no form token).
    post "/reminders/unsubscribe?#{{ t: token }.to_query}", params: { "List-Unsubscribe" => "One-Click" }
    assert_response :success
    refute @account.reload.reminder_enabled
  end

  test "the off page has Back to Set Daily and a Turn back on option, which enables 12:15 AM PT results emails" do
    token = Reminder.unsubscribe_token(@account)
    post "/reminders/unsubscribe", params: { t: token }
    assert_select "h1", "Your results email is off"
    assert_select "a.btn.primary[href='/']", "Back to Set Daily"
    again = css_select("form[action='/reminders/resubscribe'] input[name='t']").first["value"]
    assert_select "form[action='/reminders/resubscribe'] button", "Turn back on"

    post "/reminders/resubscribe", params: { t: token }
    assert_response :not_found, "the unsubscribe link can't turn email back on"
    travel Reminder::RESUBSCRIBE_LIFETIME + 1.minute do
      post "/reminders/resubscribe", params: { t: again }
      assert_response :not_found
    end

    post "/reminders/resubscribe", params: { t: again }
    assert_response :success
    assert_select "h1", "Your results email is on"
    assert_match(/12:15 AM Pacific/i, response.body)
    assert @account.reload.reminder_enabled

    post "/reminders/resubscribe", params: { t: "nope" }
    assert_response :not_found
  end

  test "a bad unsubscribe token does nothing" do
    post "/reminders/unsubscribe", params: { t: "nope" }
    assert_response :not_found
    assert_select "h1", "This link doesn’t work anymore"
    assert_select "title", "Results email | Set Daily"
    get "/reminders/unsubscribe", params: { t: "nope" }
    assert_response :not_found
    assert @account.reload.reminder_enabled
  end

  test "Play asks before signing this browser in, then opens the game" do
    token = Reminder.play_token(@account, Date.current)
    get "/play", params: { t: token, to: "daily" }
    assert_response :success
    assert_select "h1", "Play as rose@example.com?"
    assert_select "form[action='/play'][method=post] input[name='t'][value=?]", token
    assert_select "form[action='/play'][method=post] input[name='to'][value='daily']"
    assert_select "a.btn.quiet[href='/daily']", "Play without signing in"
    get "/"
    assert_select "meta[name='setgame-account']", false, "opening the link alone signs nobody in"

    post "/play", params: { t: token, to: "daily" }
    assert_redirected_to "/daily"
    get "/"
    assert_select "meta[name='setgame-account'][content='rose@example.com']"
    assert_select "meta[name='setgame-player-id'][content=?]", @account.player_id
    assert_select "meta[name='setgame-reminder'][content='480']"

    # Already signed in: straight to the game.
    get "/play", params: { t: token, to: "daily" }
    assert_redirected_to "/daily"
    get "/play", params: { t: token, to: "puzzle" }
    assert_redirected_to "/", "the Puzzle is the home page"

    reset!
    get "/play", params: { t: token, to: "daily" }
    assert_redirected_to "/daily", "a spent Play link just opens the game"
    post "/play", params: { t: token, to: "daily" }
    assert_equal 1, @account.account_sessions.count
  end

  # Before the Puzzle became the home page, `to` was a path: "/" for the Daily Deal, "/puzzle" for the Puzzle.
  test "Play links in emails sent before the Puzzle became the home page open the same game" do
    token = Reminder.play_token(@account, Date.current)
    { "/" => "/daily", "/puzzle" => "/" }.each do |to, path|
      get "/play", params: { t: token, to: to }
      assert_response :success
      assert_select "a[href=?]", path, "Play without signing in"
      assert_select "form[action='/play'][method=post] input[name='to'][value=?]", to
    end

    post "/play", params: { t: token, to: "/" }
    assert_redirected_to "/daily"
    get "/play", params: { t: token, to: "/puzzle" }
    assert_redirected_to "/", "signed in now: straight to the Puzzle"
    get "/play", params: { t: token, to: "/" }
    assert_redirected_to "/daily"
  end

  test "an expired or forged Play link just opens the game, signed out" do
    token = Reminder.play_token(@account, Date.current)
    travel 3.days do
      get "/play", params: { t: token, to: "https://evil.example/" }
      assert_redirected_to "/"
    end
    get "/"
    assert_select "meta[name='setgame-account']", false
  end

  test "finish-screen email capture sends confirm email, attaches anonymous scores, and records funnel events" do
    phone = SecureRandom.uuid
    get "/api/puzzle", headers: { "X-Player-Id" => phone }
    key = response.headers["X-Player-Key"]
    today = DailyPuzzle.today.date
    run = PuzzleRun.create!(id: SecureRandom.uuid, player_id: phone, puzzle_on: today, cards: ClassicPuzzle.new(today).cards,
                            started_at: 2.minutes.ago, completed_at: Time.current, elapsed_ms: 48_000)

    post "/api/email_capture/prompt", params: { kind: "puzzle" }, headers: { "X-Player-Id" => phone, "X-Player-Key" => key }, as: :json
    assert_response :no_content

    post "/api/sign_in",
         params: { email: "new@example.com", results_email: true, capture_source: "finish", capture_kind: "puzzle", time_zone: "America/Los_Angeles", return_to: "/" },
         headers: { "X-Player-Id" => phone, "X-Player-Key" => key }, as: :json
    assert_response :success

    mail = ResendMail.deliveries.last
    assert_equal "Confirm your Set Daily results email", mail[:subject]
    assert_match(/12:15 AM Pacific/i, mail[:html])
    assert_match(/>Confirm</, mail[:html])
    assert_nil Account.find_by(email: "new@example.com"), "nothing is sent to an unproven address"
    assert_equal 1, EmailCaptureEvent.where(event_type: "submitted", kind: "puzzle").count

    token = CGI.unescape(mail[:text][/token=([\w\-%]+)/, 1])
    get "/signin", params: { token: token }
    assert_match "Turning on your results email", response.body
    post "/signin", params: { token: token }
    assert_redirected_to "/?signed_in=1&results_email=1"

    account = Account.find_by!(email: "new@example.com")
    assert account.reminder_enabled
    assert_equal phone, account.player_id, "anonymous browser player is attached to the account"
    assert_equal account.player_id, run.reload.player_id
    assert_equal 1, EmailCaptureEvent.where(event_type: "confirmed", kind: "puzzle", account_id: account.id).count

    reset!
    travel SignInToken::LIFETIME + 1.second do
      post "/signin", params: { token: token }
      assert_response :unprocessable_entity
      assert_select "a[href=?]", "/?sign_in=1&results_email=1", text: "Send a new link"
    end
  end

  test "confirming from another device still attaches the requesting browser's anonymous run" do
    desktop = SecureRandom.uuid
    get "/api/puzzle", headers: { "X-Player-Id" => desktop }
    key = response.headers["X-Player-Key"]
    today = DailyPuzzle.today.date
    run = PuzzleRun.create!(id: SecureRandom.uuid, player_id: desktop, puzzle_on: today, cards: ClassicPuzzle.new(today).cards,
                            started_at: 2.minutes.ago, completed_at: Time.current, elapsed_ms: 52_000)

    post "/api/sign_in",
         params: { email: "cross@example.com", results_email: true, capture_source: "finish", capture_kind: "puzzle" },
         headers: { "X-Player-Id" => desktop, "X-Player-Key" => key }, as: :json
    assert_response :success
    token = CGI.unescape(ResendMail.deliveries.last[:text][/token=([\w\-%]+)/, 1])

    # Open and confirm on a fresh phone browser (different session / cookie).
    reset!
    phone = SecureRandom.uuid
    get "/api/puzzle", headers: { "X-Player-Id" => phone }
    get "/signin", params: { token: token }
    assert_select "h1", "Turn on your results email?"
    assert_select "strong", "cross@example.com"
    assert_select "button[type=submit]", "Turn on"
    assert_select "title", "Results email | Set Daily"
    assert_select "input[type=checkbox][name=include_requester][checked]"
    post "/signin", params: { token: token, include_requester: "1" }
    assert_response :see_other

    account = Account.find_by!(email: "cross@example.com")
    assert_equal account.player_id, run.reload.player_id, "desktop's finished run moved to the confirmed account"
  end

  test "a menu sign-in email stays a sign-in email" do
    post "/api/sign_in", params: { email: "menu@example.com" }, as: :json
    mail = ResendMail.deliveries.last
    assert_equal "Sign in to Set Daily", mail[:subject]
    assert_match(/>Sign in</, mail[:html])
    refute_match(/12:15 AM Pacific/i, mail[:text])
  end

  test "reminder settings need a signed-in browser and GET reflects live server state" do
    get "/api/reminder", as: :json
    assert_response :unauthorized
    patch "/api/reminder", params: { enabled: true }, as: :json
    assert_response :unauthorized

    post "/play", params: { t: Reminder.play_token(@account, Date.current) }
    get "/api/reminder", as: :json
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_equal({ "enabled" => true, "minutes" => 480 }, JSON.parse(response.body))

    patch "/api/reminder", params: { enabled: false, time_zone: "Asia/Tokyo" }, as: :json
    assert_response :success
    assert_equal false, JSON.parse(response.body)["enabled"]
    assert_equal [false, "Asia/Tokyo"], @account.reload.slice(:reminder_enabled, :time_zone).values
    get "/api/reminder", as: :json
    assert_response :success
    assert_equal({ "enabled" => false, "minutes" => 480 }, JSON.parse(response.body))
    get "/"
    assert_select "meta[name='setgame-reminder'][content='off:480']"
  end

  test "an opted-out account stays opted out when signing in through a finish-screen results email link" do
    post "/reminders/unsubscribe", params: { t: Reminder.unsubscribe_token(@account) }
    assert_response :success
    refute @account.reload.reminder_enabled
    on_since_before = @account.reminder_on_since

    reset!
    post "/api/sign_in",
         params: { email: @account.email, results_email: true, capture_source: "finish", capture_kind: "puzzle", return_to: "/" },
         as: :json
    assert_response :success
    token = CGI.unescape(ResendMail.deliveries.last[:text][/token=([\w\-%]+)/, 1])

    post "/signin", params: { token: token }
    assert_redirected_to "/?signed_in=1"

    @account.reload
    refute @account.reminder_enabled, "signing in through finish-screen capture must not undo an opt-out"
    assert_equal on_since_before, @account.reminder_on_since

    get "/api/reminder", as: :json
    assert_response :success
    assert_equal false, JSON.parse(response.body)["enabled"]
  end

  test "unsubscribe skips CSRF for RFC 8058 while resubscribe requires a CSRF token" do
    token = Reminder.unsubscribe_token(@account)
    previous = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true

    post "/reminders/unsubscribe?#{{ t: token }.to_query}", params: { "List-Unsubscribe" => "One-Click" }
    assert_response :success
    refute @account.reload.reminder_enabled
    csrf_token = css_select("form[action='/reminders/resubscribe'] input[name='authenticity_token']").first["value"]
    assert csrf_token.present?
    token = css_select("form[action='/reminders/resubscribe'] input[name='t']").first["value"]

    post "/reminders/resubscribe", params: { t: token }
    assert_response :unprocessable_entity
    refute @account.reload.reminder_enabled

    post "/reminders/resubscribe", params: { t: token, authenticity_token: csrf_token }
    assert_response :success
    assert @account.reload.reminder_enabled
  ensure
    ActionController::Base.allow_forgery_protection = previous
  end

  test "POST reminder actions are rate-limited" do
    RemindersController::POSTS_PER_MINUTE.times do
      post "/reminders/unsubscribe", params: { t: "nope" }
      assert_response :not_found
    end

    post "/reminders/unsubscribe", params: { t: "nope" }
    assert_response :too_many_requests

    travel 61.seconds do
      post "/reminders/unsubscribe", params: { t: "nope" }
      assert_response :not_found
    end
  end
end
