#!/usr/bin/env bash
# Starts and destroys a fresh Docker project. Accepts no database URL or project ref.
set -euo pipefail

reconciled=false
verify_hp=false
if [[ "${1:-}" == --verify-hp && "${2:-}" == --git ]]; then
  verify_hp=true
  shift
fi
if [[ "${1:-}" == --reconciled ]]; then
  reconciled=true
  shift
fi
if [[ $# -ne 1 ]] || [[ "$reconciled" == true && "$1" == --* ]]; then
  echo 'Usage: run_p01_local_stack.sh [--reconciled] <schema-export.zip> | --synthetic | --git-baseline | [--verify-hp] --git' >&2
  exit 2
fi

verification_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
migrations_dir="$verification_dir/../baseline/migrations"
baseline="$migrations_dir/20261206084554_p01_dev_schema_baseline.sql"
upgrade="$migrations_dir/20261206084558_p01_reconcile_storage_and_templates.sql"
hp_migration="$verification_dir/../migrations/20261206115055_coordinated_token_hp.sql"
hp_lifecycle="$verification_dir/../migrations/20261206120239_coordinated_token_lifecycle.sql"
docker info --format '{{.ServerVersion}}' >/dev/null
lab_dir="$(mktemp -d "${TMPDIR:-/tmp}/p01-replay-XXXXXXXX")"
lab_id="$(basename -- "$lab_dir")"
db_container="supabase_db_${lab_id}"
stack_started=false
cli() {
  (cd -- "$lab_dir" && CI=1 SUPABASE_EXPERIMENTAL_STACK=0 npx --yes supabase@3.5.0 --workdir "$lab_dir" "$@")
}
cleanup() {
  if [[ "$stack_started" == true ]]; then
    cli stop --no-backup >/dev/null || echo 'Could not stop the disposable local stack' >&2
  fi
  rm -rf -- "$lab_dir"
}
trap cleanup EXIT

archive="$1"
if [[ "$archive" != --git && "$archive" != --git-baseline ]]; then
  if [[ "$archive" == --synthetic ]]; then
    archive="$lab_dir/synthetic.zip"
    python3 "$verification_dir/make_p01_ci_snapshot.py" "$archive"
  fi
  python3 "$verification_dir/assemble_p01_snapshot.py" --local-stack "$archive" > "$lab_dir/replay.sql"
fi

cli init >&2
# CLI 3.5 defaults the classic project ID to the fresh work directory's basename.
if ! grep -Fxq "  \"project_id\": \"$lab_id\"," "$lab_dir/supabase/config.jsonc"; then
  echo 'Unexpected disposable Supabase project ID' >&2
  exit 1
fi
# Other local projects and concurrent CI jobs can use the default Supabase ports.
python3 - "$lab_dir/supabase/config.jsonc" <<'PY'
import re
import socket
import sys
from contextlib import ExitStack
from pathlib import Path

config = Path(sys.argv[1])
pattern = r'(?m)^([ \t]*"(?:port|shadow_port|inspector_port|smtp_port|pop3_port)"\s*:\s*)\d+'
with ExitStack() as sockets:
    def assign_port(match):
        sock = sockets.enter_context(socket.socket())
        sock.bind(("0.0.0.0", 0))
        return match[1] + str(sock.getsockname()[1])

    text, count = re.subn(pattern, assign_port, config.read_text())
    if count < 3:
        raise SystemExit("Cannot identify the disposable Supabase service ports")
    config.write_text(text)
PY
if [[ "$1" == --git || "$1" == --git-baseline ]]; then
  mkdir -p "$lab_dir/supabase/migrations"
  cp -- "$baseline" "$lab_dir/supabase/migrations/"
  if [[ "$1" == --git ]]; then cp -- "$upgrade" "$lab_dir/supabase/migrations/"; fi
  if [[ "$verify_hp" == true ]]; then cp -- "$hp_migration" "$hp_lifecycle" "$lab_dir/supabase/migrations/"; fi
fi

if docker container inspect "$db_container" >/dev/null 2>&1; then
  echo "Disposable Supabase container name already exists" >&2
  exit 1
fi

stack_started=true
cli start >/dev/null
local_psql() {
  docker exec -i -e PGPASSWORD=postgres "$db_container" \
    psql -h 127.0.0.1 -U postgres -d postgres -X -v ON_ERROR_STOP=1 "$@"
}
if [[ -f "$lab_dir/replay.sql" ]]; then
  guard_result="$lab_dir/guard.log"
  if local_psql < "$lab_dir/replay.sql" > "$guard_result" 2>&1; then
    echo 'Expected replay guard to reject an unmarked database' >&2
    exit 1
  fi
  if ! grep -Fq 'P-01 replay requires a disposable-supabase-stack' "$guard_result"; then
    cat "$guard_result" >&2
    exit 1
  fi
  {
    echo "SET dm_workspace.p01_replay = 'disposable-supabase-stack';"
    cat "$lab_dir/replay.sql"
    if [[ "$reconciled" == true ]]; then
      echo 'BEGIN;'
      cat "$upgrade"
      echo 'COMMIT;'
    fi
    echo "NOTIFY pgrst, 'reload schema';"
  } | local_psql -q
fi

if [[ "$1" == --synthetic ]]; then
  status_file="$lab_dir/status.json"
  cli status -o json > "$status_file"
  node "$verification_dir/p01_stack_smoke.mjs" "$status_file"
else
  if [[ "$1" == --git || "$1" == --git-baseline ]]; then
    applied="$(local_psql -qAtc 'SELECT version FROM supabase_migrations.schema_migrations ORDER BY version')"
    expected="${baseline##*/}"
    expected="${expected%%_*}"
    if [[ "$1" == --git ]]; then
      version="${upgrade##*/}"
      expected+=$'\n'"${version%%_*}"
    fi
    if [[ "$verify_hp" == true ]]; then
      hp_version="${hp_migration##*/}"
      hp_version="${hp_version%%_*}"
      expected+=$'\n'"$hp_version"
      lifecycle_version="${hp_lifecycle##*/}"
      lifecycle_version="${lifecycle_version%%_*}"
      expected+=$'\n'"$lifecycle_version"
    fi
    if [[ "$applied" != "$expected" ]]; then
      echo 'Unexpected migration ledger in the disposable Git replay' >&2
      exit 1
    fi
  fi
  local_psql -q < "$verification_dir/p01_stack_archive_checks.sql"
  if [[ "$1" == --git || "$reconciled" == true ]]; then
    local_psql -q < "$verification_dir/p01_stack_upgrade_checks.sql"
  fi
  if [[ "$verify_hp" == true ]]; then
    hp_tests="$verification_dir/../../tests/hp-postgres"
    local_psql -q -c 'CREATE SCHEMA hp_lab'
    {
      echo "SET hp_lab.isolated = 'disposable-supabase-stack';"
      cat "$hp_tests/coordinated-damage.sql"
    } | local_psql -q
    cli status -o json > "$lab_dir/status.json"
    node "$hp_tests/full-schema.mjs" "$lab_dir/status.json" "$hp_version" "$lifecycle_version" >&2
  fi
  {
    echo 'SET search_path = pg_catalog;'
    cat "$verification_dir/p01_schema_inventory.sql"
  } | local_psql -q --csv
fi
