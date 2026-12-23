# frozen_string_literal: true

# Where the emailed link lands. Opening it (GET) doesn't use the link up, so
# mail scanners that prefetch links can't spend it. In the browser that asked
# for the link, the page posts the token straight back, which signs it in.
# Anywhere else it asks first, naming the account: otherwise anyone could
# send a stranger their own link and have the stranger's games land in, and
# their later play happen in, the sender's account.
class SignInController < ApplicationController
  include CurrentAccount

  REDEEMS_PER_MINUTE = 20

  layout "sign_in"
  before_action :limit_create!, only: :create

  def show
    @token = params[:token].to_s
    record = SignInToken.peek(@token)
    @results_email = record&.results_email?
    return render :expired, status: :unprocessable_entity unless record&.usable?

    @email = record.email
    @merges = current_account.nil?
    @confirm = cookies.signed[SignInToken::REQUEST_COOKIE] != record.id
  end

  def create
    record = SignInToken.redeem(params[:token].to_s)
    unless record
      @results_email = SignInToken.peek(params[:token].to_s)&.results_email?
      return render :expired, status: :unprocessable_entity
    end

    cookies.delete(SignInToken::REQUEST_COOKIE)
    cookie_player = cookies.signed[:player_id].to_s
    browser_player = PlayerResolver.uuid?(cookie_player) ? cookie_player : nil
    # Prefer the redeeming browser's anonymous player, falling back to the
    # requesting browser's verified anonymous player (e.g. finished on desktop,
    # clicked confirm link on phone).
    primary_browser_player = browser_player || record.player_id
    account = AccountSignIn.call(
      email: record.email,
      browser_player_id: primary_browser_player,
      signed_in_account: current_account,
      time_zone: record.time_zone
    )
    # If confirmed from another browser, also attach the requesting browser's
    # anonymous scores/runs so tonight's midnight results email includes them.
    if record.player_id.present? && record.player_id != primary_browser_player && record.player_id != account.player_id && !Account.owns_player?(record.player_id)
      PlayerMerger.merge!(from: record.player_id, account: account)
    end

    # New accounts already start with results emails on (AccountSignIn.call).
    # Preserve an existing account's opt-out even when signing in through a
    # finish-screen or expired results-email link; only update metadata while
    # results emails remain enabled.
    if record.results_email? && account.reminder_enabled?
      account.update!(
        reminder_minutes: record.reminder_minutes || account.reminder_minutes,
        time_zone: record.time_zone.presence || account.time_zone
      )
    end

    if record.capture_source == "finish" && record.capture_kind.present?
      EmailCaptureEvent.record!(
        player_id: record.player_id || browser_player || account.player_id,
        account_id: account.id,
        day_on: DailyPuzzle.today(record.created_at).date,
        kind: record.capture_kind,
        event_type: "confirmed"
      )
    end

    end_account_session! if current_account_session
    start_account_session!(account)
    redirect_to with_signed_in_flag(record.return_to.presence || "/", results_email: record.results_email? && account.reminder_enabled?), status: :see_other
  end

  private

  def limit_create!
    return unless RateLimit.exceeded?("sign-in-create", request.remote_ip, to: REDEEMS_PER_MINUTE, within: 1.minute)

    head :too_many_requests
  end

  # The game shows a brief "Signed in as …" when it sees ?signed_in=1 (or
  # "Results email on · arrives at midnight PT" with &results_email=1), then
  # drops them from the URL.
  def with_signed_in_flag(path, results_email: false)
    uri = URI.parse(path)
    uri.query = [uri.query.presence, "signed_in=1", ("results_email=1" if results_email)].compact.join("&")
    uri.to_s
  rescue URI::InvalidURIError
    "/?signed_in=1"
  end
end
