#!/usr/bin/env bash
# Starts and destroys a fresh Docker project. Accepts no database URL or project ref.
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo 'Usage: run_p01_local_stack.sh <schema-export.zip|--synthetic>' >&2
  exit 2
fi

verification_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
docker info --format '{{.ServerVersion}}' >/dev/null
lab_dir="$(mktemp -d)"
lab_id="p01-$(basename -- "$lab_dir" | tr '[:upper:]' '[:lower:]' | tr -cd '[:alnum:]')"
db_container="supabase_db_${lab_id}"
stack_started=false
cli() {
  (cd -- "$lab_dir" && CI=1 npx --yes supabase@3.5.0 "$@")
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

cli init
# Supabase CLI versions support different local config formats. Use the emitted format.
python3 - "$lab_dir/supabase" "$lab_id" <<'PY'
import re
import sys
from pathlib import Path

directory, project_id = Path(sys.argv[1]), sys.argv[2]
for name, pattern, replacement in (
    ("config.jsonc", r'("project_id"\s*:\s*)"[^"]+"', rf'\g<1>"{project_id}"'),
    ("config.toml", r'(?m)^([ \t]*project_id\s*=\s*)"[^"]+"', rf'\g<1>"{project_id}"'),
):
    path = directory / name
    if path.is_file():
        config, count = re.subn(pattern, replacement, path.read_text())
        if count != 1:
            raise SystemExit("Cannot set exactly one unique local project ID")
        path.write_text(config)
        break
else:
    raise SystemExit("Supabase CLI produced no recognized local configuration")
PY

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

status_file="$lab_dir/status.json"
cli status -o json > "$status_file"
if [[ "$1" == --synthetic ]]; then
  node "$verification_dir/p01_stack_smoke.mjs" "$status_file"
else
  {
    echo 'SET search_path = pg_catalog;'
    cat "$verification_dir/p01_schema_inventory.sql"
  } | local_psql -q --csv
fi
