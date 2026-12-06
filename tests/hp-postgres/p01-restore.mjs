import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import path from 'node:path'
import { randomBytes } from 'node:crypto'
import { startCluster } from './cluster.mjs'
import { prepareBundledLinux } from './prepare-binaries.mjs'
const args = process.argv.slice(2)
if (args.length !== 1) throw new Error('Provide exactly one assembled P-01 SQL file')
if (!['win32', 'linux'].includes(process.platform) || process.arch !== 'x64') {
  throw new Error('Embedded PostgreSQL requires Windows or Linux x64')
}
const binaries = await import(
  `@embedded-postgres/${process.platform === 'win32' ? 'windows' : 'linux'}-x64`
)
const binDir = path.dirname(binaries.postgres)
if (process.platform === 'linux') await prepareBundledLinux(path.resolve(binDir, '../..'))
const lab = await startCluster(binDir)
try {
  const admin = await lab.connect('p01-init', 'postgres')
  const dbName = 'p01_replay_' + randomBytes(8).toString('hex')
  await admin.query(`CREATE DATABASE ${dbName} OWNER postgres`)
  const db = await lab.connect('p01-replay', dbName)
  await db.query(`
    SET ROLE postgres;
    CREATE SCHEMA extensions;
    CREATE SCHEMA auth;
    CREATE SCHEMA realtime;
    CREATE SCHEMA storage;
    GRANT USAGE ON SCHEMA auth TO authenticated, anon;
    CREATE TABLE auth.users (id uuid PRIMARY KEY, email text, raw_user_meta_data jsonb);
    CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
      SELECT coalesce(
        nullif(current_setting('request.jwt.claim.sub', true), ''),
        nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'
      )::uuid
    $$;
    CREATE FUNCTION auth.role() RETURNS text LANGUAGE sql STABLE AS $$
      SELECT current_setting('request.jwt.claim.role', true)
    $$;
    CREATE TABLE realtime.messages (topic text, extension text);
    CREATE FUNCTION realtime.topic() RETURNS text LANGUAGE sql STABLE AS $$
      SELECT current_setting('request.realtime.topic', true)
    $$;
    CREATE TABLE storage.objects (bucket_id text, name text);
    CREATE TABLE storage.buckets (
      id text PRIMARY KEY, name text NOT NULL, public boolean NOT NULL,
      file_size_limit bigint, allowed_mime_types text[]
    );
    CREATE FUNCTION storage.foldername(name text) RETURNS text[] LANGUAGE sql IMMUTABLE AS $$
      SELECT string_to_array(name, '/')
    $$;
    CREATE PUBLICATION supabase_realtime;
    ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;
    ALTER TABLE realtime.messages ENABLE ROW LEVEL SECURITY;
    SET check_function_bodies = off;
  `)
  const generated = await readFile(args[0], 'utf8')
  await assert.rejects(() => db.query(generated), /requires a disposable lab database/)
  await db.query('ROLLBACK')
  await db.query("SELECT set_config('dm_workspace.p01_replay', current_database(), false)")
  await db.query(generated)
  await db.query('SET check_function_bodies = on; SET search_path = pg_catalog')
  const inventorySql = await readFile(
    new URL('../../supabase/verification/p01_schema_inventory.sql', import.meta.url),
    'utf8'
  )
  const inventory = (await db.query(inventorySql)).rows
  assert.equal(inventory.filter((x) => x.kind === 'relation').length, 34)
  assert.equal(inventory.filter((x) => x.kind === 'routine').length, 31)
  await db.query('RESET search_path')
  const archiveChecks = await readFile(
    new URL('../../supabase/verification/p01_stack_archive_checks.sql', import.meta.url),
    'utf8'
  )
  await db.query(archiveChecks)
  const migration = (filename) =>
    readFile(new URL(`../../supabase/migrations/${filename}`, import.meta.url), 'utf8')
  const templatesSql = await migration('20261113125548_entity_templates.sql')
  await db.query('BEGIN')
  try {
    await assert.rejects(() => db.query(templatesSql), { code: '42P07' })
  } finally {
    await db.query('ROLLBACK')
  }
  const tokenArtSql = await migration('20261114073437_private_token_art.sql')
  await db.query('BEGIN')
  try {
    await db.query(tokenArtSql)
    const bucket = await db.query(`
      SELECT public, file_size_limit::integer AS size, allowed_mime_types AS types
      FROM storage.buckets WHERE id = 'token-art'
    `)
    assert.deepEqual(bucket.rows, [
      { public: false, size: 2097152, types: ['image/png', 'image/jpeg', 'image/webp'] },
    ])
    const policies = await db.query(`
      SELECT policyname, cmd FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname IN ('Read current visible token art', 'Upload own token art') ORDER BY policyname
    `)
    assert.deepEqual(policies.rows, [
      { policyname: 'Read current visible token art', cmd: 'SELECT' },
      { policyname: 'Upload own token art', cmd: 'INSERT' },
    ])
  } finally {
    await db.query('ROLLBACK')
  }
  const dm = '00000000-0000-4000-8000-000000000001'
  const player = '00000000-0000-4000-8000-000000000002'
  const other = '00000000-0000-4000-8000-000000000003'
  for (const [id, name] of [
    [dm, 'fixture-dm'],
    [player, 'fixture-player'],
    [other, 'fixture-other'],
  ]) {
    await db.query('INSERT INTO auth.users (id,email,raw_user_meta_data) VALUES ($1,$2,$3)', [
      id,
      name + '@example.invalid',
      { username: name, display_name: name },
    ])
  }
  const campaign = (
    await db.query(
      "INSERT INTO public.campaigns(name,owner_id) VALUES ('P01 fixture',$1) RETURNING id",
      [dm]
    )
  ).rows[0].id
  await db.query(
    "INSERT INTO public.campaign_members(campaign_id,user_id,role) VALUES ($1,$2,'player')",
    [campaign, player]
  )
  const publicId = '00000000-0000-4000-8000-000000000011'
  const draftId = '00000000-0000-4000-8000-000000000012'
  for (const [id, published] of [
    [publicId, true],
    [draftId, false],
  ]) {
    await db.query(
      "INSERT INTO public.sessions(id,campaign_id,title,starts_at,created_by) VALUES ($1,$2,'Fixture',now(),$3)",
      [id, campaign, dm]
    )
    await db.query(
      "INSERT INTO public.session_recaps(session_id,events,published) VALUES ($1,'Fixture',$2)",
      [id, published]
    )
  }
  for (const [id, expected] of [
    [dm, [publicId, draftId]],
    [player, [publicId]],
    [other, []],
  ]) {
    await db.query('SET ROLE authenticated')
    await db.query("SELECT set_config('request.jwt.claim.sub',$1,false)", [id])
    const visible = await db.query(
      'SELECT session_id FROM public.session_recaps ORDER BY session_id'
    )
    assert.deepEqual(
      visible.rows.map((r) => r.session_id),
      expected
    )
  }
  console.error(
    `Guard verified. Restored ${inventory.length} objects. Migration trials and recap role checks passed.`
  )
  console.log(JSON.stringify(inventory))
} finally {
  await lab.stop()
}
