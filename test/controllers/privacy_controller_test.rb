# frozen_string_literal: true

require "test_helper"

class PrivacyControllerTest < ActionDispatch::IntegrationTest
  test "GET /privacy renders the privacy policy" do
    get "/privacy"
    assert_response :success
    assert_select "h1", "Privacy Policy"
    assert_includes response.body, "setdaily.app"
    assert_includes response.body, "set.tido.site"
    assert_includes response.body, "APNs"
    assert_includes response.body, "deal@setdaily.app"
  end
end
