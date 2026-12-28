# frozen_string_literal: true

Rails.application.configure do
  analytics = "https://analytics.tido.site"
  # Development's live reload script and socket.
  livereload = Rails.env.development? ? ["http://localhost:*", "http://127.0.0.1:*", "ws://localhost:*", "ws://127.0.0.1:*"] : []

  config.content_security_policy do |policy|
    policy.default_src :self
    policy.base_uri :self
    policy.object_src :none
    policy.frame_ancestors :none
    policy.form_action :self
    policy.script_src :self, analytics, *livereload.first(2)
    policy.connect_src :self, analytics, *livereload
    # Layouts carry inline <style> blocks and style attributes.
    policy.style_src :self, :unsafe_inline
    policy.img_src :self, :data, :blob
    policy.font_src :self, :data
    policy.media_src :self, :data, :blob
    policy.manifest_src :self
  end

  config.content_security_policy_nonce_generator = ->(_request) { SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[script-src]
  config.content_security_policy_report_only = ENV["SETGAME_CSP_REPORT_ONLY"] == "1"

  config.action_dispatch.default_headers = config.action_dispatch.default_headers.merge(
    "Permissions-Policy" => "camera=(), microphone=(), geolocation=(), payment=(), usb=(), browsing-topics=()"
  )
end
