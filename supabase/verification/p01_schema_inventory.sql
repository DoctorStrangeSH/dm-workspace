-- Read-only catalog inventory. Run with search_path = pg_catalog on PostgreSQL 17.
-- Inspect definition fingerprints without exporting function bodies or table data.
WITH relations AS (
  SELECT c.*, n.nspname AS schema_name, format('%I.%I', n.nspname, c.relname) AS object_name
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public' AND c.relkind IN ('r', 'p', 'v', 'm', 'S', 'f')
),
objects(kind, identity, definition) AS (
  SELECT 'relation', r.object_name, jsonb_build_array(
    r.relkind, pg_get_userbyid(r.relowner), r.relrowsecurity, r.relforcerowsecurity, r.reloptions,
    ARRAY(SELECT a::text FROM unnest(coalesce(r.relacl,
      acldefault(CASE WHEN r.relkind = 'S' THEN 's' ELSE 'r' END::"char", r.relowner))) a ORDER BY a::text),
    CASE WHEN r.relkind IN ('v', 'm') THEN pg_get_viewdef(r.oid) END
  )
  FROM relations r
  UNION ALL
  SELECT 'column', r.object_name || '.' || quote_ident(a.attname), jsonb_build_array(
    a.attnum, format_type(a.atttypid, a.atttypmod), a.attnotnull, a.attidentity, a.attgenerated,
    pg_get_expr(d.adbin, d.adrelid), nc.nspname, col.collname,
    ARRAY(SELECT acl::text FROM unnest(a.attacl) acl ORDER BY acl::text)
  )
  FROM relations r
  JOIN pg_attribute a ON a.attrelid = r.oid AND a.attnum > 0 AND NOT a.attisdropped
  LEFT JOIN pg_attrdef d ON d.adrelid = r.oid AND d.adnum = a.attnum
  LEFT JOIN pg_collation col ON col.oid = a.attcollation
  LEFT JOIN pg_namespace nc ON nc.oid = col.collnamespace
  WHERE r.relkind <> 'S'
  UNION ALL
  SELECT 'constraint', r.object_name || '.' || quote_ident(c.conname),
    jsonb_build_array(pg_get_constraintdef(c.oid), c.convalidated)
  FROM relations r JOIN pg_constraint c ON c.conrelid = r.oid
  UNION ALL
  SELECT 'index', r.object_name || '.' || quote_ident(c.relname),
    jsonb_build_array(pg_get_indexdef(c.oid), i.indisvalid, i.indisready)
  FROM relations r JOIN pg_index i ON i.indrelid = r.oid
  JOIN pg_class c ON c.oid = i.indexrelid
  UNION ALL
  SELECT 'sequence', r.object_name,
    jsonb_build_array(format_type(s.seqtypid, NULL), s.seqstart, s.seqincrement,
                      s.seqmax, s.seqmin, s.seqcache, s.seqcycle)
  FROM relations r JOIN pg_sequence s ON s.seqrelid = r.oid
  UNION ALL
  SELECT 'routine', format('%I.%I(%s)', n.nspname, p.proname, pg_get_function_identity_arguments(p.oid)),
    jsonb_build_array(
      pg_get_functiondef(p.oid), pg_get_userbyid(p.proowner),
      ARRAY(SELECT a::text FROM unnest(coalesce(p.proacl, acldefault('f', p.proowner))) a ORDER BY a::text)
    )
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public' AND p.prokind IN ('f', 'p', 'w')
  UNION ALL
  SELECT 'trigger', format('%I.%I.%I', n.nspname, c.relname, t.tgname),
    jsonb_build_array(pg_get_triggerdef(t.oid), t.tgenabled)
  FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE NOT t.tgisinternal AND (
    n.nspname = 'public' OR (n.nspname, c.relname) IN (('auth', 'users'), ('storage', 'objects'), ('realtime', 'messages'))
  )
  UNION ALL
  SELECT 'policy', format('%I.%I.%I', schemaname, tablename, policyname),
    jsonb_build_array(permissive, ARRAY(SELECT role::text FROM unnest(roles) role ORDER BY role::text),
                      cmd, qual, with_check)
  FROM pg_policies
  WHERE schemaname = 'public' OR (schemaname, tablename) IN (('storage', 'objects'), ('realtime', 'messages'))
  UNION ALL
  SELECT 'enum', format('%I.%I', n.nspname, t.typname),
    jsonb_agg(e.enumlabel ORDER BY e.enumsortorder)
  FROM pg_enum e JOIN pg_type t ON t.oid = e.enumtypid
  JOIN pg_namespace n ON n.oid = t.typnamespace
  WHERE n.nspname = 'public'
  GROUP BY n.nspname, t.typname
  UNION ALL
  SELECT 'default_acl', format('%s:%s:%s', pg_get_userbyid(d.defaclrole),
    coalesce(n.nspname, '(global)'), d.defaclobjtype),
    to_jsonb(ARRAY(SELECT a::text FROM unnest(d.defaclacl) a ORDER BY a::text))
  FROM pg_default_acl d LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
  WHERE n.nspname = 'public' OR d.defaclnamespace = 0
)
SELECT kind, identity, encode(sha256(convert_to(definition::text, 'UTF8')), 'hex') AS fingerprint
FROM objects
ORDER BY kind COLLATE "C", identity COLLATE "C";
