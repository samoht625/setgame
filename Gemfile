source "https://rubygems.org"

# Any Ruby 3.3 or newer, so the production host's system Ruby 3.3 still boots.
# .ruby-version names a patched release; see DEPLOYMENT.md.
ruby ">= 3.3.0"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.4"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Bundle and transpile JavaScript [https://github.com/rails/jsbundling-rails]
gem "jsbundling-rails"
# Bundle and process CSS [https://github.com/rails/cssbundling-rails]
gem "cssbundling-rails"
# SQLite holds accounts, sessions, scores, player settings and the multiplayer snapshot
gem "sqlite3", "~> 2.9"
# Direct HTTP/2 client for Apple Push Notification service (APNs)
gem "httpx", "~> 1.3"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
# gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
# Use Windows platform groups recognized by Bundler
gem "tzinfo-data", platforms: %i[ mingw mswin x64_mingw jruby ]

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false


group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri mingw mswin x64_mingw ], require: "debug/prelude"

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", "~> 8.1", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"

  # Process manager for running multiple processes [https://github.com/ddollar/foreman]
  gem "foreman"

  # LiveReload for automatic browser refresh [https://github.com/guard/guard-livereload]
  gem "rack-livereload"
  gem "guard"
  gem "guard-livereload", require: false
end
