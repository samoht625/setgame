#!/usr/bin/env bash
# Rebuild assets, back up and migrate SQLite, refresh systemd units, restart production.
# Intended entrypoint for auto-deploy / post-pull on the Linux host.
#
# Self-contained: env, gems, assets, backup, db:prepare, unit refresh, restart.
# If a step after the backup fails, the previous release is put back.
# Opt into the shared www-restart handoff with SETGAME_USE_ORCHESTRATOR=1
# (after SQLite/env/unit prep) if you want the shared host script to finish.
#
# Env:
#   SETGAME_SKIP_RESTART=1       — prepare only (used by install-setgame-service)
#   SETGAME_USE_ORCHESTRATOR=1   — hand off to ~/www/scripts/www-restart.sh after prepare
#   SETGAME_ALLOW_LOCAL_BACKUP=1 — deploy with only the local rollback copy when the NAS backup fails
#   SETGAME_HEALTH_TIMEOUT=60    — seconds to wait for /up after a restart
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ORCHESTRATOR="$(cd "$ROOT/.." && pwd)/scripts/www-restart.sh"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
HEALTH_URL="http://127.0.0.1:7778/up"
cd "$ROOT"

if [[ -d "${HOME}/.rbenv/bin" ]]; then
  export PATH="${HOME}/.rbenv/bin:${HOME}/.rbenv/shims:${PATH}"
fi
if command -v rbenv >/dev/null 2>&1; then
  eval "$(rbenv init - bash)" 2>/dev/null || true
fi

prepare_sqlite_runtime() {
  echo "==> Ensuring production env + SQLite data dir"
  # shellcheck disable=SC1091
  source "$ROOT/scripts/ensure-prod-env.sh"
  STATE_DIR="$(dirname "$DATABASE_PATH")/deploy"
  mkdir -p "$STATE_DIR"
  chmod 700 "$STATE_DIR"
}

refresh_unit() {
  echo "==> Refresh systemd user unit"
  mkdir -p "$UNIT_DIR"
  install -m 0644 "$ROOT/deploy/setgame.service" "$UNIT_DIR/setgame.service"
  systemctl --user daemon-reload 2>/dev/null || true
}

install_ruby_deps() {
  echo "==> Bundler (production, vendor/bundle)"
  bundle config set --local path 'vendor/bundle'
  bundle config set --local without 'development:test'
  bundle config set --local deployment 'true'
  bundle install --quiet
}

build_assets() {
  echo "==> JS / CSS"
  if ! command -v yarn >/dev/null 2>&1; then
    echo "set-prod: yarn is required (yarn.lock pins JS dependencies)" >&2
    return 1
  fi
  yarn install --frozen-lockfile --production=false
  yarn build
  yarn build:css

  echo "==> Rails assets"
  RAILS_ENV=production "$ROOT/scripts/setgame-with-bundle.sh" rake assets:precompile
}

schema_version() {
  sqlite3 "$DATABASE_PATH" "SELECT COALESCE(MAX(version), '') FROM schema_migrations;" 2>/dev/null || true
}

# Saves what a rollback needs: the running release's assets and its database.
save_rollback_point() {
  PREVIOUS_COMMIT="$(cat "$STATE_DIR/current-commit" 2>/dev/null || true)"
  if [[ -z "$PREVIOUS_COMMIT" ]]; then
    # The first deploy with rollback support: fall back to where the last pull started.
    PREVIOUS_COMMIT="$(git -C "$ROOT" rev-parse --verify -q ORIG_HEAD || true)"
    if [[ -n "$PREVIOUS_COMMIT" ]] && ! git -C "$ROOT" merge-base --is-ancestor "$PREVIOUS_COMMIT" HEAD; then
      PREVIOUS_COMMIT=""
    fi
  fi
  rm -rf "$STATE_DIR/rollback"
  mkdir -p "$STATE_DIR/rollback"
  for dir in public/assets app/assets/builds; do
    if [[ -d "$ROOT/$dir" ]]; then
      mkdir -p "$STATE_DIR/rollback/$(dirname "$dir")"
      # No ACLs: the sandboxed deploy cannot set the ones app isolation adds (EINVAL).
      cp -R --preserve=timestamps,links "$ROOT/$dir" "$STATE_DIR/rollback/$dir"
    fi
  done
  if [[ -f "$UNIT_DIR/setgame.service" ]]; then
    cp "$UNIT_DIR/setgame.service" "$STATE_DIR/rollback/setgame.service"
  fi
}

backup_database() {
  SCHEMA_BEFORE=""
  [[ -f "$DATABASE_PATH" ]] || return 0
  echo "==> Backing up SQLite before migrating"
  if ! command -v sqlite3 >/dev/null 2>&1; then
    echo "set-prod: the sqlite3 command is required for backups (sudo apt install sqlite3)" >&2
    exit 1
  fi
  if ! "$ROOT/scripts/setgame-backup.sh" predeploy; then
    if [[ "${SETGAME_ALLOW_LOCAL_BACKUP:-}" != "1" ]]; then
      echo "set-prod: NAS backup failed; fix it or rerun with SETGAME_ALLOW_LOCAL_BACKUP=1" >&2
      exit 1
    fi
    echo "set-prod: continuing with only the local rollback copy" >&2
  fi
  sqlite3 "$DATABASE_PATH" ".timeout 10000" ".backup '$STATE_DIR/rollback/database.sqlite3'"
  SCHEMA_BEFORE="$(schema_version)"
}

prepare_database() {
  echo "==> SQLite schema (db:prepare)"
  RAILS_ENV=production "$ROOT/scripts/setgame-with-bundle.sh" rails db:prepare
}

wait_for_health() {
  local deadline=$((SECONDS + ${SETGAME_HEALTH_TIMEOUT:-60}))
  while ((SECONDS < deadline)); do
    if systemctl --user is-active --quiet setgame.service && curl -fsS -m 3 -o /dev/null "$HEALTH_URL" 2>/dev/null; then
      return 0
    fi
    sleep 1
  done
  return 1
}

restart_service() {
  echo "==> Restart setgame"
  systemctl --user restart setgame.service
  if wait_for_health; then
    echo "Set Game restarted OK: https://setdaily.app"
    echo "  DB: ${DATABASE_PATH:-unknown}"
  else
    echo "set-prod: $HEALTH_URL did not come up — check: journalctl --user -u setgame -n 50" >&2
    systemctl --user status setgame.service --no-pager || true
    return 1
  fi
}

rollback() {
  trap - ERR
  set +e
  local current
  current="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null)"
  if [[ -z "$PREVIOUS_COMMIT" || "$PREVIOUS_COMMIT" == "$current" ]]; then
    echo "set-prod: deploy failed and there is no earlier release to roll back to" >&2
    exit 1
  fi
  if [[ -n "$(git -C "$ROOT" status --porcelain --untracked-files=no)" ]]; then
    echo "set-prod: deploy failed; the checkout has local changes, so it was not rolled back" >&2
    exit 1
  fi
  echo "set-prod: deploy failed; rolling back to $PREVIOUS_COMMIT" >&2
  systemctl --user stop setgame.service

  if [[ -f "$STATE_DIR/rollback/database.sqlite3" && "$(schema_version)" != "$SCHEMA_BEFORE" ]]; then
    echo "set-prod: restoring the database from before the migration" >&2
    sqlite3 "$DATABASE_PATH" ".timeout 10000" ".restore '$STATE_DIR/rollback/database.sqlite3'"
  fi

  git -C "$ROOT" reset --hard "$PREVIOUS_COMMIT"
  for dir in public/assets app/assets/builds; do
    if [[ -d "$STATE_DIR/rollback/$dir" ]]; then
      rm -rf "${ROOT:?}/$dir"
      cp -R --preserve=timestamps,links "$STATE_DIR/rollback/$dir" "$ROOT/$dir"
    fi
  done
  yarn install --frozen-lockfile --production=false >/dev/null 2>&1
  bundle install --quiet
  if [[ -f "$STATE_DIR/rollback/setgame.service" ]]; then
    install -m 0644 "$STATE_DIR/rollback/setgame.service" "$UNIT_DIR/setgame.service"
    systemctl --user daemon-reload
  fi

  if [[ "${SETGAME_SKIP_RESTART:-}" != "1" ]]; then
    systemctl --user start setgame.service
    if wait_for_health; then
      echo "set-prod: rolled back; the previous release is serving" >&2
    else
      echo "set-prod: the previous release did not come up either" >&2
    fi
  fi
  exit 1
}

# Reminder emails, iOS push reminders, daily cleanup and the NAS backup.
install_timers() {
  echo "==> Timers"
  mkdir -p "$UNIT_DIR"
  local name
  for name in setgame-reminders setgame-push-reminders setgame-cleanup setgame-backup; do
    install -m 0644 "$ROOT/deploy/$name.service" "$UNIT_DIR/$name.service"
    install -m 0644 "$ROOT/deploy/$name.timer" "$UNIT_DIR/$name.timer"
  done
  systemctl --user daemon-reload
  systemctl --user enable --now setgame-reminders.timer setgame-push-reminders.timer setgame-cleanup.timer setgame-backup.timer
  systemctl --user restart setgame-reminders.timer setgame-push-reminders.timer setgame-cleanup.timer setgame-backup.timer
}

record_release() {
  git -C "$ROOT" rev-parse HEAD >"$STATE_DIR/current-commit" 2>/dev/null || true
}

chmod +x "$ROOT/scripts/"*.sh 2>/dev/null || true
prepare_sqlite_runtime
save_rollback_point
backup_database

# Always install gems before any restart so sqlite3 is present for ExecStartPre.
install_ruby_deps

if [[ -x "$ORCHESTRATOR" && "${SETGAME_USE_ORCHESTRATOR:-}" == "1" && "${SETGAME_SKIP_RESTART:-}" != "1" ]]; then
  # Env, unit, gems, and schema are prepared here.
  prepare_database
  refresh_unit
  install_timers
  record_release
  echo "==> Handing off to $ORCHESTRATOR setgame"
  exec "$ORCHESTRATOR" setgame
fi

set -E
trap rollback ERR
build_assets
prepare_database
refresh_unit

if [[ "${SETGAME_SKIP_RESTART:-}" == "1" ]]; then
  trap - ERR
  install_timers
  record_release
  echo "Prepared (restart skipped)."
  exit 0
fi

restart_service
trap - ERR
record_release
install_timers
