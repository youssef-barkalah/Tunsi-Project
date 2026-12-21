#!/usr/bin/env bash
# Runs the migrations + RLS tests on a throw-away local PostgreSQL cluster.
# Needs PostgreSQL server binaries (no network, no accounts, no cost).
# Usage: bash supabase/tests/run_local.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PGBIN="${PGBIN:-$(ls -d /usr/lib/postgresql/*/bin 2>/dev/null | sort -V | tail -1)}"
WORK="$(mktemp -d)"
PORT="${PGPORT:-55432}"
trap 'sudo_stop 2>/dev/null || true' EXIT

# initdb refuses to run as root, so drop to an unprivileged user when needed.
if [ "$(id -u)" -eq 0 ]; then
  id tunsi_pg >/dev/null 2>&1 || useradd -m tunsi_pg
  chown tunsi_pg "$WORK"
  RUN=(runuser -u tunsi_pg --)
  chmod -R a+rX "$ROOT/supabase"
else
  RUN=()
fi

sudo_stop() { "${RUN[@]}" "$PGBIN/pg_ctl" -D "$WORK/data" -m immediate stop >/dev/null; rm -rf "$WORK"; }

"${RUN[@]}" "$PGBIN/initdb" -D "$WORK/data" -A trust -U postgres -E UTF8 --locale="${TUNSI_PG_LOCALE:-C.UTF-8}" >/dev/null
"${RUN[@]}" "$PGBIN/pg_ctl" -D "$WORK/data" -o "-p $PORT -k $WORK -c listen_addresses=''" -l "$WORK/log" -w start >/dev/null

PSQL=("${RUN[@]}" psql -h "$WORK" -p "$PORT" -U postgres -v ON_ERROR_STOP=1 -q)
"${PSQL[@]}" -d postgres -c "create database tunsi_test" >/dev/null

echo "== stub =="        && "${PSQL[@]}" -d tunsi_test -f "$ROOT/supabase/tests/00_local_supabase_stub.sql"
for f in "$ROOT"/supabase/migrations/*.sql; do
  echo "== migrate: $(basename "$f") =="; "${PSQL[@]}" -d tunsi_test -f "$f"
done
STATUS=0
for suite in rls_tests backup_tests orthography_tests dictionary_tests revision_tests word_tests; do
  echo "== $suite =="
  OUT="$WORK/$suite.out"; ERR="$WORK/$suite.err"; S=0
  "${PSQL[@]}" -d tunsi_test -t -A -f "$ROOT/supabase/tests/$suite.sql" >"$OUT" 2>"$ERR" || S=$?
  grep -E '\|(PASS|FAIL)\|' "$OUT" || true
  grep -E '^[0-9]+\|[0-9]+$' "$OUT" | awk -F'|' -v s="$suite" '{print s ": passed=" $1 "  failed=" $2}' || true
  if [ -s "$ERR" ]; then grep -v "^$" "$ERR" | tail -8 || true; fi
  if [ "$S" -ne 0 ]; then STATUS=$S; fi
done
exit $STATUS
