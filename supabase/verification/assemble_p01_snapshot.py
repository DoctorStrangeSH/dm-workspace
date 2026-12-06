"""Assemble a schema-only pg-delta archive for disposable PostgreSQL replay."""

import argparse
import json
from collections import defaultdict
from pathlib import PurePosixPath
from zipfile import ZipFile

from pglast import ast, enums, parse_sql, split
from pglast.stream import RawStream


def read_archive(path):
    files = {}
    with ZipFile(path) as archive:
        for info in archive.infolist():
            member = PurePosixPath(info.filename.replace("\\", "/"))
            if member.is_absolute() or ".." in member.parts:
                raise ValueError(f"Unexpected archive path: {info.filename}")
            if member.suffix != ".sql" and member.name != ".pgdelta-export.json":
                continue
            key = str(PurePosixPath(*member.parts[1:]))
            if key in files or info.file_size > 1_000_000:
                raise ValueError(f"Duplicate or oversized archive entry: {info.filename}")
            files[key] = archive.read(info).decode("utf-8")

    manifest = json.loads(files.pop(".pgdelta-export.json"))
    order = manifest["loadOrder"]
    if (
        manifest["formatVersion"] != 1
        or manifest["profile"] != "supabase"
        or not manifest["redactSecrets"]
        or len(order) != len(files)
        or set(order) != set(files)
    ):
        raise ValueError("Expected a complete redacted Supabase schema-export manifest")
    return ((name, files[name]) for name in order)


def ordered_statements(files, *, local_stack=False):
    phases = defaultdict(list)

    def render(statement):
        return RawStream()(statement)

    for filename, contents in files:
        for sql in split(contents):
            stmt = parse_sql(sql)[0].stmt
            match type(stmt).__name__:
                case "CommentStmt" | "GrantStmt" if filename == "public/schema.sql":
                    phase = 0
                case "AlterDefaultPrivilegesStmt" if filename == "public/adp_wipes.sql":
                    phase = 0
                case "CreateExtensionStmt":
                    phase = 1
                    if local_stack:
                        stmt.if_not_exists = True
                        sql = render(stmt)
                case "CommentStmt":
                    phase = 1
                case "CreateEnumStmt":
                    phase = 2
                case "CreateStmt":
                    phase = 3
                    foreign_keys = []
                    for item in stmt.tableElts:
                        if isinstance(item, ast.Constraint) and item.contype == enums.ConstrType.CONSTR_FOREIGN:
                            foreign_keys.append(item)
                        if isinstance(item, ast.ColumnDef) and any(
                            constraint.contype == enums.ConstrType.CONSTR_FOREIGN
                            for constraint in (item.constraints or ())
                        ):
                            raise ValueError(f"Unsupported column-level foreign key in {filename}")
                    if foreign_keys:
                        stmt.tableElts = tuple(item for item in stmt.tableElts if item not in foreign_keys)
                        sql = render(stmt)
                        for key in foreign_keys:
                            phases[5].append(f"ALTER TABLE {render(stmt.relation)} ADD {render(key)};")
                case "CreateFunctionStmt":
                    phase = 4
                case "AlterTableStmt" | "IndexStmt":
                    phase = 5
                case "CreatePolicyStmt" | "CreateTrigStmt":
                    phase = 6
                case "GrantStmt" | "AlterDefaultPrivilegesStmt" | "AlterPublicationStmt":
                    phase = 7
                case _:
                    raise ValueError(f"Unsupported statement in {filename}: {type(stmt).__name__}")
            phases[phase].append(sql.strip() + ";")
    return [sql for phase in sorted(phases) for sql in phases[phase]]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive")
    parser.add_argument("--local-stack", action="store_true", help="Target a fresh lab-owned Supabase stack")
    args = parser.parse_args()
    statements = ordered_statements(read_archive(args.archive), local_stack=args.local_stack)
    database_check = (
        "current_database() <> 'postgres'"
        " OR to_regclass('auth.users') IS NULL"
        " OR to_regclass('storage.objects') IS NULL"
        " OR to_regclass('realtime.messages') IS NULL"
        if args.local_stack else "current_database() !~ '^p01_replay_[a-f0-9]{16}$'"
    )
    marker = "disposable-supabase-stack" if args.local_stack else "disposable lab database"
    marker_setting = "'disposable-supabase-stack'" if args.local_stack else "current_database()"
    print(f"""BEGIN;
DO $p01_guard$
BEGIN
  IF {database_check}
     OR inet_server_addr() IS DISTINCT FROM '127.0.0.1'::inet
     OR current_setting('dm_workspace.p01_replay', true) IS DISTINCT FROM {marker_setting}
  THEN
    RAISE EXCEPTION 'P-01 replay requires a {marker}';
  END IF;
END
$p01_guard$;
SET LOCAL check_function_bodies = off;""")
    print("\n\n".join(statements))
    print("\nCOMMIT;")


if __name__ == "__main__":
    main()
