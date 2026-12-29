# frozen_string_literal: true

require "base64"
require "httpx"
require "json"
require "openssl"

# Direct HTTP/2 Apple Push Notification service (APNs) delivery using Apple's
# token-based (.p8 ES256 JWT) authentication.
#
# Configured via env vars:
#   APNS_KEY_ID      — 10-character Key ID from Apple Developer
#   APNS_TEAM_ID     — 10-character Apple Team ID
#   APNS_PRIVATE_KEY — PEM contents of AuthKey_<KEY_ID>.p8 (literal \n allowed)
#   APNS_KEY_PATH    — alternative path to AuthKey_<KEY_ID>.p8 on disk
#   APNS_BUNDLE_ID   — APNs topic / bundle id (default: app.setdaily.ios)
module ApnsClient
  PRODUCTION_HOST = "https://api.push.apple.com"
  SANDBOX_HOST = "https://api.sandbox.push.apple.com"
  DEFAULT_BUNDLE_ID = "app.setdaily.ios"
  # Apple requires reusing a provider JWT for at least 20 minutes and rejects
  # tokens older than 60 minutes.
  JWT_TTL = 50.minutes
  EXPIRATION_TTL = 12.hours

  Result = Struct.new(:ok, :status, :apns_id, :reason, :error, :unregistered, :skipped, keyword_init: true) do
    def ok? = !!ok
    def unregistered? = !!unregistered
    def skipped? = !!skipped
  end

  mattr_accessor :deliveries, default: []

  @jwt_lock = Mutex.new
  @jwt_cache = nil

  module_function

  def key_id
    ENV["APNS_KEY_ID"].presence
  end

  def team_id
    ENV["APNS_TEAM_ID"].presence || ENV["APPLE_TEAM_ID"].presence
  end

  def bundle_id
    ENV["APNS_BUNDLE_ID"].presence || DEFAULT_BUNDLE_ID
  end

  def private_key_pem
    inline = ENV["APNS_PRIVATE_KEY"].presence
    return inline.gsub('\n', "\n") if inline

    path = ENV["APNS_KEY_PATH"].presence
    return File.read(path) if path && File.file?(path) && File.readable?(path)

    nil
  end

  def missing_config
    missing = []
    missing << "APNS_KEY_ID" if key_id.nil?
    missing << "APNS_TEAM_ID" if team_id.nil?
    missing << "APNS_PRIVATE_KEY/APNS_KEY_PATH" if private_key_pem.nil?
    missing
  end

  def configured?
    missing_config.empty?
  end

  def host_for(environment)
    environment.to_s == "sandbox" ? SANDBOX_HOST : PRODUCTION_HOST
  end

  def reset_jwt_cache!
    @jwt_lock.synchronize { @jwt_cache = nil }
  end

  # Builds (and caches up to JWT_TTL) an ES256 provider authentication JWT.
  def provider_jwt(now: Time.current, key_id: self.key_id, team_id: self.team_id, pem: self.private_key_pem)
    fingerprint = [ key_id, team_id, OpenSSL::Digest::SHA256.hexdigest(pem.to_s) ]

    @jwt_lock.synchronize do
      if @jwt_cache && @jwt_cache[:fingerprint] == fingerprint && (now - @jwt_cache[:issued_at]) < JWT_TTL
        return @jwt_cache[:jwt]
      end

      jwt = build_jwt(key_id: key_id, team_id: team_id, pem: pem, issued_at: now)
      @jwt_cache = { fingerprint: fingerprint, issued_at: now, jwt: jwt }
      jwt
    end
  end

  def build_jwt(key_id:, team_id:, pem:, issued_at: Time.current)
    header = base64url({ alg: "ES256", kid: key_id }.to_json)
    claims = base64url({ iss: team_id, iat: issued_at.to_i }.to_json)
    signing_input = "#{header}.#{claims}"

    pkey = OpenSSL::PKey.read(pem)
    der_signature = pkey.sign("SHA256", signing_input)
    raw_signature = der_to_raw_ecdsa(der_signature)

    "#{signing_input}.#{base64url(raw_signature)}"
  end

  def deliver(device_token:, payload:, logger: Rails.logger, http_client: nil, now: Time.current)
    if Rails.env.test? && http_client.nil? && !configured?
      deliveries << {
        device_token_id: device_token.id,
        token: device_token.token,
        environment: device_token.environment,
        host: host_for(device_token.environment),
        topic: bundle_id,
        payload: payload
      }
      return Result.new(ok: true, status: 200, apns_id: "test-#{deliveries.length}")
    end

    unless configured?
      missing = missing_config.join(", ")
      logger.info("[ApnsClient] APNs not configured (missing #{missing}); skipping push device_id=#{device_token.id} env=#{device_token.environment} payload=#{payload.to_json}")
      return Result.new(ok: false, skipped: true, error: "APNs not configured (missing #{missing})")
    end

    post(device_token: device_token, payload: payload, logger: logger, http_client: http_client, now: now)
  end

  def post(device_token:, payload:, logger: Rails.logger, http_client: nil, now: Time.current)
    url = "#{host_for(device_token.environment)}/3/device/#{device_token.token}"
    headers = {
      "authorization" => "bearer #{provider_jwt(now: now)}",
      "apns-topic" => bundle_id,
      "apns-push-type" => "alert",
      "apns-priority" => "10",
      "apns-expiration" => (now + EXPIRATION_TTL).to_i.to_s,
      "content-type" => "application/json"
    }

    client = http_client || default_http_client
    response = client.post(url, headers: headers, body: payload.to_json)

    if defined?(HTTPX::ErrorResponse) && response.is_a?(HTTPX::ErrorResponse)
      message = response.error.to_s.first(300)
      logger.error("[ApnsClient] APNs request failed device_id=#{device_token.id}: #{message}")
      return Result.new(ok: false, error: message)
    end

    status = response.status.to_i
    body = response.body.to_s
    apns_id = response.headers["apns-id"]

    if status == 200
      return Result.new(ok: true, status: 200, apns_id: apns_id)
    end

    reason = parse_reason(body)
    if status == 410 || reason == "Unregistered"
      device_token.update!(disabled_at: now)
      logger.info("[ApnsClient] APNs 410 Unregistered; disabled device_id=#{device_token.id}")
      return Result.new(ok: false, status: status, reason: reason || "Unregistered", unregistered: true, error: body.first(300))
    end

    logger.warn("[ApnsClient] APNs refused device_id=#{device_token.id} status=#{status} reason=#{reason}: #{body.first(300)}")
    Result.new(ok: false, status: status, reason: reason, error: body.first(300))
  rescue StandardError => e
    logger.error("[ApnsClient] APNs exception device_id=#{device_token.id} #{e.class}: #{e.message}")
    Result.new(ok: false, error: "#{e.class}: #{e.message}".first(300))
  end

  def default_http_client
    HTTPX.with(
      timeout: { connect_timeout: 5, operation_timeout: 10 },
      ssl: { alpn_protocols: [ "h2" ] }
    )
  end

  # Converts an OpenSSL ASN.1 DER-encoded ECDSA signature into the 64-byte
  # IEEE P1363 (r || s) binary format required by RFC 7515 ES256 JWTs.
  def der_to_raw_ecdsa(der_signature)
    asn1 = OpenSSL::ASN1.decode(der_signature)
    r = asn1.value[0].value.to_s(2).rjust(32, "\x00")[-32, 32]
    s = asn1.value[1].value.to_s(2).rjust(32, "\x00")[-32, 32]
    r + s
  end

  def base64url(bytes)
    Base64.urlsafe_encode64(bytes, padding: false)
  end

  def parse_reason(body)
    return nil if body.blank?

    JSON.parse(body)["reason"]
  rescue JSON::ParserError
    nil
  end
end
