#!/usr/bin/env bash
# Back up the production SQLite database to the NAS and prune old copies.
#
#   scripts/setgame-backup.sh            # scheduled backup
#   scripts/setgame-backup.sh predeploy  # backup taken before a migration
#
# Env:
#   SETGAME_BACKUP_MOUNT  mountpoint that must be mounted (default /mnt/nas)
#   SETGAME_BACKUP_DIR    directory under that mount (default /mnt/nas/backups/setgame)
#   SETGAME_BACKUP_KEEP   copies kept per kind (default 14)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "$ROOT/scripts/ensure-prod-env.sh" >/dev/null

KIND="${1:-scheduled}"
MOUNT="${SETGAME_BACKUP_MOUNT:-/mnt/nas}"
DEST="${SETGAME_BACKUP_DIR:-$MOUNT/backups/setgame}"
KEEP="${SETGAME_BACKUP_KEEP:-14}"

fail() {
  echo "setgame-backup: $*" >&2
  exit 1
}

[[ "$KIND" =~ ^[a-z]+$ ]] || fail "invalid backup kind: $KIND"
[[ "$KEEP" =~ ^[1-9][0-9]*$ ]] || fail "SETGAME_BACKUP_KEEP must be a positive number"
command -v sqlite3 >/dev/null 2>&1 || fail "the sqlite3 command is required (sudo apt install sqlite3)"
[[ -f "$DATABASE_PATH" ]] || fail "no database at $DATABASE_PATH"

# Touch the mount first so an automounted share is attached before the check.
ls "$MOUNT" >/dev/null 2>&1 || true
mountpoint -q "$MOUNT" || fail "$MOUNT is not mounted; refusing to write a backup to the local disk"

case "$DEST/" in
  "${MOUNT%/}/"*) ;;
  *) fail "SETGAME_BACKUP_DIR ($DEST) must be under $MOUNT" ;;
esac
[[ "$DEST" != *..* ]] || fail "SETGAME_BACKUP_DIR must not contain .."

umask 077
mkdir -p "$DEST"
NAME="setgame-$KIND-$(date +%Y%m%d-%H%M%S).sqlite3"
WORK="$(mktemp -d "$(dirname "$DATABASE_PATH")/.backup.XXXXXX")"
trap 'rm -rf "$WORK"; rm -f "$DEST/.$NAME.partial"' EXIT

# Take the copy on local disk, check it, then move the finished file over.
sqlite3 "$DATABASE_PATH" ".timeout 10000" ".backup '$WORK/copy.sqlite3'"
sqlite3 "$WORK/copy.sqlite3" "PRAGMA journal_mode=DELETE;" >/dev/null
[[ "$(sqlite3 "$WORK/copy.sqlite3" "PRAGMA quick_check;")" == "ok" ]] || fail "backup failed its integrity check"

cp "$WORK/copy.sqlite3" "$DEST/.$NAME.partial"
mv "$DEST/.$NAME.partial" "$DEST/$NAME"

find "$DEST" -maxdepth 1 -type f -name "setgame-$KIND-*.sqlite3" -printf '%f\n' \
  | sort -r | tail -n +"$((KEEP + 1))" \
  | while IFS= read -r old; do rm -f "$DEST/$old"; done

echo "setgame-backup: wrote $DEST/$NAME"
