#!/usr/bin/env bash
# Rotate Rails master key + secret_key_base after a leak. Run from repo root.
# The current key comes from RAILS_MASTER_KEY or config/master.key.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

KEY_PATH="$ROOT/config/master.key"
ENC_PATH="$ROOT/config/credentials.yml.enc"
TS="$(date +%Y%m%d%H%M%S)"

if [[ ! -f "$KEY_PATH" && -z "${RAILS_MASTER_KEY:-}" ]]; then
  echo "Missing $KEY_PATH — put the current key there first, or set RAILS_MASTER_KEY." >&2
  exit 1
fi

umask 077
if [[ -f "$KEY_PATH" ]]; then
  cp "$KEY_PATH" "$KEY_PATH.compromised.$TS"
fi
cp "$ENC_PATH" "$ENC_PATH.compromised.$TS"

bundle exec ruby <<'RUBY'
require "active_support/encrypted_configuration"
require "fileutils"
require "securerandom"
require "pathname"

root = Pathname.new(Dir.pwd)
key_path = root.join("config/master.key")
enc_path = root.join("config/credentials.yml.enc")

current = ActiveSupport::EncryptedConfiguration.new(
  config_path: enc_path,
  key_path: key_path,
  env_key: "RAILS_MASTER_KEY",
  raise_if_missing_key: true
)
puts "Decrypted existing credentials (top-level keys only):"
current.config.each_key { |key| puts "  #{key}" }

new_key = ActiveSupport::EncryptedFile.generate_key
new_yaml = "secret_key_base: #{SecureRandom.hex(64)}\n"
staged_key = root.join("config/master.key.new")
staged_enc = root.join("config/credentials.yml.enc.compromised.new")

begin
  File.write(staged_key, new_key, perm: 0o600)
  File.chmod(0o600, staged_key)
  staged = lambda do
    ActiveSupport::EncryptedConfiguration.new(
      config_path: staged_enc,
      key_path: staged_key,
      env_key: "SETGAME_ROTATION_UNUSED_KEY",
      raise_if_missing_key: true
    )
  end
  ENV.delete("SETGAME_ROTATION_UNUSED_KEY")
  staged.call.write(new_yaml)
  abort "New credentials did not decrypt with the new key; nothing changed." unless staged.call.read == new_yaml

  File.rename(staged_enc, enc_path)
  File.rename(staged_key, key_path)
ensure
  FileUtils.rm_f(staged_key)
  FileUtils.rm_f(staged_enc)
end
puts "Wrote new config/master.key and config/credentials.yml.enc"
RUBY

echo ""
echo "Next steps:"
echo "  1. deploy/setgame.env → RAILS_MASTER_KEY=\$(cat config/master.key)"
echo "  2. systemctl --user restart setgame"
echo "  3. Purge git history (SECURITY.md) and force-push"
echo "  4. Resolve the GitGuardian alert on GitHub"
