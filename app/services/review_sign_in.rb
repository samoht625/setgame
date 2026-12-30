# frozen_string_literal: true

# A demo sign-in for App Review, which can't read a sign-in email. Off unless
# SETGAME_REVIEW_EMAIL and SETGAME_REVIEW_CODE (6 digits) are both set. That
# one address is sent no email and signs in with the fixed code, under the
# same request and attempt limits as everyone else.
module ReviewSignIn
  def self.email
    Account.normalize_email(ENV["SETGAME_REVIEW_EMAIL"]) if code
  end

  def self.code
    code = ENV["SETGAME_REVIEW_CODE"].to_s.strip
    code if code.match?(SignInToken::CODE_PATTERN)
  end

  def self.for?(email)
    email.present? && email == self.email
  end

  # The fixed code for the review address, or nil for anyone else.
  def self.code_for(email)
    code if for?(email)
  end
end
