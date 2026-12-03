#!/usr/bin/env bash
#
# Elite ERP — the SHARED restore implementation (shared-VPS isolation, 3 Dec 2026). NOT an entry point. It is run only
# by the two entry points, each of which FIXES its own coordinator identity:
#   scripts/restore.sh      Elite ERP production          identity erp, kind build
#   scripts/restore-po.sh   Platform Owner staging        identity po,  kind build
# It takes no identity argument. It refuses to run as root, and refuses unless a GENUINE coordinator ancestor holds a
# build operation of this system (erp or po), as proven by /usr/local/sbin/vps-op-lockproof. Environment markers and
# caller-chosen lock files prove nothing. The restore steps below are those of scripts/restore.sh at 621f156, unchanged
# except for where script_dir points.
#
# Elite ERP — restore from a backup produced by scripts/backup.sh (Stage 11 Part 8).
#
# Restores a pg_dump into a TARGET database and re-applies the immutable-audit
# triggers afterwards.
#
# The optional second argument untars a LEGACY LOCAL uploads archive. It has no
# ability to recover Vercel Blob objects, and scripts/backup.sh does not produce
# an archive of them — so on the current deployment there is nothing to pass and
# a database-only restore leaves every uploaded file a broken link. See
# docs/security/backup-dr.md, "Restoring", before assuming otherwise.
#
# Required env:
#   DATABASE_URL      target postgres connection string (empty DB + app role ready)
# Args:
#   $1   path to the .dump (or .dump.gpg) file
#   $2   optional path to the uploads .tar.gz (or .tar.gz.gpg)
#
# Usage: DATABASE_URL=... ./scripts/restore.sh backups/elite-erp-db-<ts>.dump [backups/elite-erp-uploads-<ts>.tar.gz]
set -euo pipefail
[ "$(id -u)" -ne 0 ] || { echo "restore-core: refusing to run as root (this file is writable by the application account)" >&2; exit 64; }
/usr/local/sbin/vps-op-lockproof erp build 2> /dev/null || /usr/local/sbin/vps-op-lockproof po build 2> /dev/null ||
  { echo "restore-core: not inside a coordinated build operation: run scripts/restore.sh (ERP) or scripts/restore-po.sh (Platform Owner staging)" >&2; exit 64; }

DATABASE_URL="${DATABASE_URL:?DATABASE_URL is required}"
db_arg="${1:?path to the database dump is required}"
uploads_arg="${2:-}"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"   # scripts/ (this file is scripts/lib/restore-core.sh)
tmp_files=()
cleanup() { for f in "${tmp_files[@]:-}"; do [ -n "$f" ] && rm -f "$f"; done; }
trap cleanup EXIT

decrypt_if_needed() {
  local src="$1"
  if [[ "$src" == *.gpg ]]; then
    local out="${src%.gpg}"
    echo "[restore] decrypting $src" >&2
    gpg --yes --batch --decrypt "$src" > "$out"
    tmp_files+=("$out")
    echo "$out"
  else
    echo "$src"
  fi
}

db_file="$(decrypt_if_needed "$db_arg")"

echo "[restore] restoring database from $db_file"
pg_restore --no-owner --no-privileges --clean --if-exists -d "$DATABASE_URL" "$db_file"

if [ -n "$uploads_arg" ]; then
  uploads_file="$(decrypt_if_needed "$uploads_arg")"
  echo "[restore] restoring uploads from $uploads_file"
  tar -xzf "$uploads_file" -C "$(dirname "$script_dir")"
fi

echo "[restore] re-applying immutable-audit triggers"
psql "$DATABASE_URL" -f "$script_dir/../drizzle/immutable_audit.sql"

echo "[restore] done. Verify: AUTH_SECRET + FIELD_ENCRYPTION_KEYS match the source,"
echo "         then start the app and confirm login + a field-decryption check."
