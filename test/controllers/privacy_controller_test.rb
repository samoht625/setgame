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
    assert_select "a[href='/support#contact']"
    assert_not_includes response.body, "deal@setdaily.app"
    assert_includes response.body, "Delete Account"
  end

  test "GET /support renders the support page" do
    get "/support"
    assert_response :success
    assert_select "h1", "Support"
    assert_select "form#support-form[action='/api/feedback']" do
      assert_select "textarea[name=message]"
      assert_select "input[name=contact]"
      assert_select "input[name=website]"
    end
    assert_not_includes response.body, "deal@setdaily.app"
  end
end
