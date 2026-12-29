# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc,
  # Exact names, since these would partially match nearly everything: the
  # reminder links' signed token (?t=), the player key on /cable (?key=), and
  # the 6-digit sign-in code (code).
  /\At\z/, /\Akey\z/, /\Acode\z/
]
