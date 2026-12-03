#!/usr/bin/env bash
# Public-safe static test of the restore entry points (shared-VPS isolation, 3 Dec 2026): no root, no server.
#   bash ops/vps-isolation/restore-entries-test.sh
# scripts/restore.sh (Elite ERP production, identity erp) and scripts/restore-po.sh (Platform Owner staging, identity po)
# share scripts/lib/restore-core.sh. Each entry fixes its identity; all three refuse root and refuse unless the host's
# lock-proof helper proves a genuine coordinated build op. These files are byte-identical on the ERP release branch.
set -uo pipefail; export LC_ALL=C
R="$(cd "$(dirname "$0")/../.." && pwd)"; E1="$R/scripts/restore.sh"; E2="$R/scripts/restore-po.sh"; CORE="$R/scripts/lib/restore-core.sh"
P=0; F=0; S=0
t() { local n="$1"; shift; if "$@" > /dev/null 2>&1; then echo "PASS $n"; P=$((P + 1)); else echo "FAIL $n"; F=$((F + 1)); fi; }
t "restore.sh fixes identity erp" bash -c '[ "$(grep -c "^readonly RESTORE_IDENTITY=erp$" "$1")" = 1 ]' _ "$E1"
t "restore-po.sh fixes identity po" bash -c '[ "$(grep -c "^readonly RESTORE_IDENTITY=po$" "$1")" = 1 ]' _ "$E2"
t "no identity comes from the caller" bash -c '! grep -qE "RESTORE_IDENTITY=\\$|IDENTITY=\\$\{?[0-9A-Z_]" "$1" "$2" "$3"' _ "$E1" "$E2" "$CORE"
t "entries: root refused, then the lock proof, before the shared implementation runs" bash -c 'for f in "$@"; do a=$(grep -n "id -u)\" -ne 0" "$f" | cut -d: -f1); b=$(grep -n "^/usr/local/sbin/vps-op-lockproof" "$f" | cut -d: -f1); c=$(grep -n "^exec /bin/bash" "$f" | cut -d: -f1); [ -n "$a" ] && [ "$a" -lt "$b" ] && [ "$b" -lt "$c" ] || exit 1; done' _ "$E1" "$E2"
t "shared implementation: root refused and a genuine erp/po build op required before any restore step" bash -c 'a=$(grep -n "id -u)\" -ne 0" "$1" | cut -d: -f1); b=$(grep -n "vps-op-lockproof erp build" "$1" | cut -d: -f1); c=$(grep -n "^DATABASE_URL=" "$1" | cut -d: -f1); [ "$a" -lt "$b" ] && [ "$b" -lt "$c" ]' _ "$CORE"
if [ -x /usr/local/sbin/vps-op-lockproof ]; then echo "SKIP refusal runs (a coordinator is installed here: use the disposable Linux package)"; S=$((S + 1))
else
  t "ERP entry outside a coordinated op: 64" bash -c 'DATABASE_URL=postgres://invalid bash "$1" none.dump; [ $? = 64 ]' _ "$E1"
  t "PO entry outside a coordinated op: 64" bash -c 'DATABASE_URL=postgres://invalid bash "$1" none.dump; [ $? = 64 ]' _ "$E2"
  t "shared implementation run directly: 64" bash -c 'DATABASE_URL=postgres://invalid bash "$1" none.dump; [ $? = 64 ]' _ "$CORE"
  t "forged markers prove nothing: 64" bash -c 'VPS_OP_ACTIVE=po:build VPS_OP_GUARD_PASS=1 DATABASE_URL=postgres://invalid bash "$1" none.dump; [ $? = 64 ]' _ "$E2"
fi
echo "RESTORE-ENTRIES pass=$P fail=$F skip=$S"; [ "$F" -eq 0 ]
