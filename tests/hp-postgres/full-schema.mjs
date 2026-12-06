import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { setTimeout } from 'node:timers/promises'
import pg from 'pg'

const status = JSON.parse(await readFile(process.argv[2], 'utf8'))
const url = new URL(status.DB_URL)
assert.equal(url.protocol, 'postgresql:')
assert.ok(['localhost', '127.0.0.1'].includes(url.hostname))
assert.equal(url.username, 'postgres')
assert.equal(url.pathname, '/postgres')
assert.ok(url.port && !url.search)
url.hostname = '127.0.0.1'

const pool = new pg.Pool({
  connectionString: url.toString(),
  max: 3,
  connectionTimeoutMillis: 5000,
  statement_timeout: 10000,
})
const id = (n) => '00000000-0000-4000-8000-' + String(n).padStart(12, '0')
const owner = id(1),
  campaign = id(2),
  character = id(3)
const scenes = [id(4), id(5)],
  tokens = [id(6), id(7)]
const damage = async (client, token, amount) =>
  (await client.query("SELECT hp_lab.coordinated_linked_hp($1,$2,'damage') AS hp", [token, amount]))
    .rows[0].hp

async function assertHp(value) {
  const { rows } = await pool.query(
    `SELECT character.data_json, ARRAY(
       SELECT token.hp_current FROM public.tokens token
       WHERE token.character_id = character.id ORDER BY token.id
     ) AS token_hp
     FROM public.characters character WHERE character.id = $1`,
    [character]
  )
  assert.deepEqual(rows, [
    {
      data_json: { hp: { current: value, max: 20 }, notes: 'retain' },
      token_hp: [value, value],
    },
  ])
}

try {
  assert.deepEqual(
    (
      await pool.query('SELECT version FROM supabase_migrations.schema_migrations ORDER BY version')
    ).rows.map(({ version }) => version),
    ['20261206084554', '20261206084558']
  )
  assert.equal(
    (await pool.query('SELECT count(*)::int AS count FROM public.campaigns')).rows[0].count,
    0
  )
  const { rows: privileges } = await pool.query(`
    SELECT
      count(*)::int AS count,
      bool_and(NOT has_function_privilege('authenticated', p.oid, 'EXECUTE')
        AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
        AND NOT has_function_privilege('service_role', p.oid, 'EXECUTE')) AS private
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname = 'hp_lab'
  `)
  assert.deepEqual(privileges, [{ count: 9, private: true }])
  await pool.query(
    `INSERT INTO auth.users (id, email, raw_user_meta_data)
    VALUES ($1,'hp-fixture@example.invalid','{"username":"hp-fixture"}')`,
    [owner]
  )
  await pool.query("INSERT INTO public.campaigns(id,name,owner_id) VALUES ($1,'HP fixture',$2)", [
    campaign,
    owner,
  ])
  await pool.query(
    `INSERT INTO public.characters(id,campaign_id,user_id,name,data_json)
     VALUES ($1,$2,$3,'HP fixture','{"hp":{"current":20,"max":20},"notes":"retain"}')`,
    [character, campaign, owner]
  )
  for (const [index, scene] of scenes.entries()) {
    await pool.query("INSERT INTO public.scenes(id,campaign_id,name) VALUES ($1,$2,'HP fixture')", [
      scene,
      campaign,
    ])
    await pool.query('SELECT hp_lab.coordinated_linked_token($1,$2,$3)', [
      tokens[index],
      scene,
      character,
    ])
  }
  await assertHp(20)

  const first = await pool.connect()
  const second = await pool.connect()
  let queued
  try {
    await first.query('BEGIN')
    assert.equal(await damage(first, tokens[0], 3), 17)
    queued = damage(second, tokens[1], 4)
    queued.catch(() => {})
    let blocked = false
    for (let attempt = 0; attempt < 60 && !blocked; attempt++) {
      const info = await pool.query('SELECT $1::integer = ANY(pg_blocking_pids($2)) AS blocked', [
        first.processID,
        second.processID,
      ])
      blocked = info.rows[0].blocked
      if (!blocked) await setTimeout(50)
    }
    assert.ok(blocked, 'Second connection did not wait for the linked-character lock')
    await assertHp(20)
    await first.query('COMMIT')
    assert.equal(await queued, 13)
    await assertHp(13)

    await first.query('BEGIN')
    assert.equal(await damage(first, tokens[0], 1), 12)
    await first.query('ROLLBACK')
    await assertHp(13)
  } finally {
    await first.query('ROLLBACK')
    await queued?.catch(() => {})
    first.release()
    second.release()
  }
  console.log(
    'Full Supabase schema: 20 → 17 → 13, both scenes synchronized, rollback and prototype ACL verified'
  )
} finally {
  await pool.end()
}
