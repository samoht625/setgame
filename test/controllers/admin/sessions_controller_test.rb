# frozen_string_literal: true

require "test_helper"

module Admin
  class SessionsControllerTest < ActionDispatch::IntegrationTest
    TOKEN = "test-admin-secret-token-42-0123456789"

    test "login and logout fail closed with 404 when SETGAME_ADMIN_TOKEN is unset or blank" do
      [nil, "", "   ", "too-short"].each do |blank_token|
        with_admin_token(blank_token) do
          get "/admin/login"
          assert_response :not_found
          assert_equal "no-store", response.headers["Cache-Control"]
          assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]

          post "/admin/login", params: { username: "admin", password: "anything" }
          assert_response :not_found

          delete "/admin/logout"
          assert_response :not_found

          post "/admin/logout"
          assert_response :not_found
        end
      end
    end

    test "GET /admin/login renders a password-manager-friendly form with CSRF, noindex, and no-store" do
      with_admin_token(TOKEN) do
        with_forgery_protection do
          get "/admin/login"
          assert_response :success
          assert_equal "no-store", response.headers["Cache-Control"]
          assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
          assert_select "meta[name='robots'][content='noindex, nofollow']"
          assert_select "meta[name='color-scheme'][content='light dark']"
          assert_select "form[action='/admin/login'][method='post']" do
            assert_select "input[type='hidden'][name='authenticity_token'][value]"
            assert_select "input[name='username'][autocomplete='username'][value='admin']"
            assert_select "input[type='password'][name='password'][autocomplete='current-password']"
            assert_select "button[type='submit']"
          end

          # Verify the rendered CSRF token actually authorizes POST /admin/login.
          csrf_token = css_select("form[action='/admin/login'] input[name='authenticity_token']").first["value"]
          post "/admin/login", params: { authenticity_token: csrf_token, username: "admin", password: TOKEN }
          assert_redirected_to "/admin/email_metrics"
        end
      end
    end

    test "POST /admin/login resets session, sets signed HttpOnly SameSite=Lax 30d cookie, and redirects to safe return path" do
      travel_to Time.utc(2026, 12, 8, 18, 0, 0) do
        with_admin_token(TOKEN) do
          # Unauthenticated HTML request stores the safe /admin path in session.
          get "/admin/email_metrics?window=7"
          assert_response :found
          assert_redirected_to "/admin/login"
          old_session_id = session.id.public_id
          assert_equal "/admin/email_metrics?window=7", session[:admin_return_to]

          # Login over HTTPS verifies Secure flag as well.
          https!
          post "/admin/login", params: { username: "tido", password: TOKEN }
          assert_response :see_other
          assert_redirected_to "/admin/email_metrics?window=7"

          refute_equal old_session_id, session.id.public_id, "session must be rotated on login"
          assert_nil session[:admin_return_to], "return path cleared by reset_session"

          set_cookies = Array(response.headers["Set-Cookie"])
          admin_cookie = set_cookies.find { |c| c.start_with?("setgame_admin=") }
          assert admin_cookie, "expected setgame_admin Set-Cookie header"
          assert_match(/path=\/admin/i, admin_cookie)
          assert_match(/httponly/i, admin_cookie)
          assert_match(/samesite=lax/i, admin_cookie)
          assert_match(/secure/i, admin_cookie)
          refute_includes admin_cookie, TOKEN, "raw token must not appear in cookie"

          expires_match = admin_cookie.match(/expires=([^;]+)/i)
          assert expires_match, "expected expires attribute on setgame_admin cookie"
          expires_at = Time.httpdate(expires_match[1])
          assert_in_delta 30.days.from_now.to_i, expires_at.to_i, 5

          # Cookie grants access to /admin/email_metrics.
          get "/admin/email_metrics"
          assert_response :success

          # Visiting /admin/login while already authenticated redirects away.
          get "/admin/login"
          assert_redirected_to "/admin/email_metrics"

          # Visiting /admin/login while already authenticated with a safe return_to honors it.
          get "/admin/login", params: { return_to: "/admin/email_metrics?window=14" }
          assert_redirected_to "/admin/email_metrics?window=14"

          # Visiting /admin/login while already authenticated with an unsafe return_to falls back.
          get "/admin/login", params: { return_to: "https://evil.com" }
          assert_redirected_to "/admin/email_metrics"
        end
      end
    end

    test "logging out revokes a copied admin cookie" do
      with_admin_token(TOKEN) do
        post "/admin/login", params: { username: "admin", password: TOKEN }
        copied = cookies[:setgame_admin]
        delete "/admin/logout"
        cookies[:setgame_admin] = copied
        get "/admin/email_metrics"
        assert_redirected_to "/admin/login"
      end
    end

    test "failed header attempts share the login rate limit" do
      with_admin_token(TOKEN) do
        Admin::BaseController::FAILED_LOGIN_LIMIT.times do
          get "/admin/email_metrics.json", headers: { "X-Admin-Token" => "wrong" }
          assert_response :unauthorized
        end
        get "/admin/email_metrics.json", headers: { "X-Admin-Token" => TOKEN }
        assert_response :too_many_requests
        post "/admin/login", params: { username: "admin", password: TOKEN }
        assert_response :too_many_requests
      end
    end

    test "rejects tampered or unsigned admin cookies" do
      with_admin_token(TOKEN) do
        cookies[:setgame_admin] = TOKEN
        get "/admin/email_metrics"
        assert_response :found
        assert_redirected_to "/admin/login"
      end
    end

    test "rotating SETGAME_ADMIN_TOKEN invalidates existing signed admin cookies" do
      with_admin_token(TOKEN) do
        post "/admin/login", params: { username: "admin", password: TOKEN }
        assert_redirected_to "/admin/email_metrics"

        get "/admin/email_metrics"
        assert_response :success
      end

      with_admin_token("rotated-new-admin-token-99-0123456789") do
        get "/admin/email_metrics"
        assert_response :found
        assert_redirected_to "/admin/login"
      end
    end

    test "rejects external, protocol-relative, backslash, traversal, and non-/admin return paths" do
      unsafe_paths = [
        "https://evil.com/admin/email_metrics",
        "http://evil.com",
        "//evil.com/admin/email_metrics",
        "///evil.com/admin",
        "/\\evil.com",
        "/admin\\@evil.com",
        "/admin/email_metrics\\evil",
        "/admin/../stats",
        "/admin//evil.com",
        "/admin_evil",
        "/admin.evil.com",
        "/stats",
        "/",
        "/admin/login",
        "/admin/logout",
        "javascript:alert(1)"
      ]

      with_admin_token(TOKEN) do
        unsafe_paths.each do |bad_path|
          reset!
          get "/admin/login", params: { return_to: bad_path }
          assert_response :success
          assert_nil session[:admin_return_to], "should not store unsafe return_to #{bad_path.inspect}"

          post "/admin/login", params: { username: "admin", password: TOKEN, return_to: bad_path }
          assert_redirected_to "/admin/email_metrics", "unsafe return_to #{bad_path.inspect} should fall back to /admin/email_metrics"
        end
      end
    end

    test "POST /admin/login returns 422 on invalid password and rate limits failed attempts per IP with 429" do
      with_admin_token(TOKEN) do
        SessionsController::FAILED_LOGIN_LIMIT.times do
          post "/admin/login", params: { username: "admin", password: "wrong-password" }
          assert_response :unprocessable_entity
          assert_equal "no-store", response.headers["Cache-Control"]
          assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
          assert_select ".error[role='alert']", "Invalid credentials."
        end

        # Past the limit: even the right password gets 429 from this IP.
        post "/admin/login", params: { username: "admin", password: TOKEN }
        assert_response :too_many_requests
        assert_equal "no-store", response.headers["Cache-Control"]
        assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
        assert_select ".error[role='alert']", /Too many failed attempts/

        # A different IP is not blocked.
        post "/admin/login",
             params: { username: "admin", password: TOKEN },
             headers: { "REMOTE_ADDR" => "203.0.113.42" }
        assert_redirected_to "/admin/email_metrics"

        # Original IP unlocks after the 15-minute window expires.
        reset!
        travel SessionsController::FAILED_LOGIN_WINDOW + 1.second do
          post "/admin/login", params: { username: "admin", password: TOKEN }
          assert_redirected_to "/admin/email_metrics"
        end
      end
    end

    test "DELETE and POST /admin/logout clear the session and admin cookie and redirect to /admin/login" do
      with_admin_token(TOKEN) do
        %i[delete post].each do |http_method|
          reset!
          post "/admin/login", params: { username: "admin", password: TOKEN }
          assert_redirected_to "/admin/email_metrics"
          logged_in_session_id = session.id.public_id

          get "/admin/email_metrics"
          assert_response :success

          public_send(http_method, "/admin/logout")
          assert_response :see_other
          assert_redirected_to "/admin/login"
          refute_equal logged_in_session_id, session.id.public_id

          get "/admin/email_metrics"
          assert_response :found
          assert_redirected_to "/admin/login"
        end
      end
    end

    private

    def with_admin_token(value)
      previous = ENV["SETGAME_ADMIN_TOKEN"]
      value.nil? ? ENV.delete("SETGAME_ADMIN_TOKEN") : ENV["SETGAME_ADMIN_TOKEN"] = value
      yield
    ensure
      previous.nil? ? ENV.delete("SETGAME_ADMIN_TOKEN") : ENV["SETGAME_ADMIN_TOKEN"] = previous
    end

    def with_forgery_protection
      previous = ActionController::Base.allow_forgery_protection
      ActionController::Base.allow_forgery_protection = true
      yield
    ensure
      ActionController::Base.allow_forgery_protection = previous
    end
  end
end
