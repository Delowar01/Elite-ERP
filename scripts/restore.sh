#!/usr/bin/env bash
#
# Elite ERP — restore from a backup produced by scripts/backup.sh: the Elite ERP PRODUCTION ENTRY POINT.
# Shared-VPS isolation (3 Dec 2026): this entry FIXES its coordinator identity (erp, kind build); a caller cannot choose
# another one. The restore itself is the shared implementation scripts/lib/restore-core.sh (the other entry point is
# scripts/restore-po.sh). Run it only inside a coordinated erp build operation, as the application account (never root):
#   sudo -u <application account> -H /usr/local/sbin/vps-op erp build -- bash scripts/restore.sh <dump> [<uploads>]
# with DATABASE_URL in that account's environment (never on a command line). Outside such an operation it refuses (64):
# the proof is /usr/local/sbin/vps-op-lockproof (a GENUINE coordinator ancestor holds the erp build locks). The
# coordinator's identity map lets only that environment's application account (and root) take erp locks.
#
# Required env:   DATABASE_URL  target postgres connection string (empty DB + app role ready)
# Args:           $1 the .dump (or .dump.gpg) file; $2 optional legacy uploads .tar.gz (or .tar.gz.gpg)
set -euo pipefail
readonly RESTORE_IDENTITY=erp
[ "$(id -u)" -ne 0 ] || { echo "restore: refusing to run as root (this file is writable by the application account); run it as the application account" >&2; exit 64; }
/usr/local/sbin/vps-op-lockproof "$RESTORE_IDENTITY" build 2> /dev/null ||
  { echo "restore: not inside a coordinated $RESTORE_IDENTITY build operation; run: vps-op $RESTORE_IDENTITY build -- bash $0 <dump> [<uploads>]" >&2; exit 64; }
exec /bin/bash "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/restore-core.sh" "$@"
