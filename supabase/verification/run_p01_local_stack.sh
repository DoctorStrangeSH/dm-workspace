#!/usr/bin/env bash
# Starts and destroys a fresh Docker project. Accepts no database URL or project ref.
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo 'Usage: run_p01_local_stack.sh <schema-export.zip|--synthetic>' >&2
  exit 2
fi

verification_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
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
if [[ "$archive" == --synthetic ]]; then
  archive="$lab_dir/synthetic.zip"
  python3 "$verification_dir/make_p01_ci_snapshot.py" "$archive"
fi
python3 "$verification_dir/assemble_p01_snapshot.py" --local-stack "$archive" > "$lab_dir/replay.sql"

cli init >&2
# CLI 3.5 defaults the classic project ID to the fresh work directory's basename.
if ! grep -Fxq "  \"project_id\": \"$lab_id\"," "$lab_dir/supabase/config.jsonc"; then
  echo 'Unexpected disposable Supabase project ID' >&2
  exit 1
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
  echo "NOTIFY pgrst, 'reload schema';"
} | local_psql -q

if [[ "$1" == --synthetic ]]; then
  status_file="$lab_dir/status.json"
  cli status -o json > "$status_file"
  node "$verification_dir/p01_stack_smoke.mjs" "$status_file"
else
  local_psql -q < "$verification_dir/p01_stack_archive_checks.sql"
  {
    echo 'SET search_path = pg_catalog;'
    cat "$verification_dir/p01_schema_inventory.sql"
  } | local_psql -q --csv
fi
