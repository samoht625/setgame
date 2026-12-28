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
    requester = requester_player(record)
    @requester_games = @confirm && requester.present? && PlayerMerger.any_games?(requester)
  end

  def create
    record = SignInToken.redeem(params[:token].to_s)
    unless record
      @results_email = SignInToken.peek(params[:token].to_s)&.results_email?
      return render :expired, status: :unprocessable_entity
    end

    same_browser = cookies.signed[SignInToken::REQUEST_COOKIE] == record.id
    cookies.delete(SignInToken::REQUEST_COOKIE)
    browser_player = cookie_player
    # The browser that asked for the link may be someone else's, so on another
    # device its games join the account only when the owner agrees.
    requester = requester_player(record) if same_browser || params[:include_requester] == "1"
    account = AccountSignIn.call(
      email: record.email,
      browser_player_id: browser_player || requester,
      signed_in_account: current_account,
      time_zone: record.time_zone
    )
    PlayerMerger.merge!(from: requester, account: account) if browser_player && requester && requester != account.player_id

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

  def cookie_player
    id = cookies.signed[:player_id].to_s
    id if PlayerResolver.uuid?(id) && PlayerResolver.anonymous?(id)
  end

  # The anonymous player of the browser that asked for this link, when that
  # is another browser and this one isn't signed in to some account.
  def requester_player(record)
    id = record.player_id
    return unless current_account.nil? && PlayerResolver.uuid?(id)
    return if id == cookies.signed[:player_id].to_s

    id if PlayerResolver.anonymous?(id)
  end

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
