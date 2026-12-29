# frozen_string_literal: true

# Apple App Site Association for iOS Universal Links (/.well-known/apple-app-site-association).
class WellKnownController < ActionController::API
  DEFAULT_TEAM_ID = "TEAM_ID_PLACEHOLDER"
  DEFAULT_BUNDLE_ID = "app.setdaily.ios"

  def apple_app_site_association
    team_id = ENV["APPLE_TEAM_ID"].presence || ENV["APNS_TEAM_ID"].presence || DEFAULT_TEAM_ID
    bundle_id = ENV["APNS_BUNDLE_ID"].presence || DEFAULT_BUNDLE_ID
    app_id = "#{team_id}.#{bundle_id}"

    response.headers["Cache-Control"] = "public, max-age=3600"
    render json: {
      applinks: {
        apps: [],
        details: [
          {
            appID: app_id,
            appIDs: [ app_id ],
            paths: [ "/signin*" ],
            components: [
              {
                "/": "/signin*",
                comment: "Matches Set Daily magic sign-in links"
              }
            ]
          }
        ]
      }
    }, content_type: "application/json"
  end
end
