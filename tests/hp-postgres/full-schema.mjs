import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { readFile } from 'node:fs/promises'
import { setTimeout } from 'node:timers/promises'
import pg from 'pg'

const status = JSON.parse(await readFile(process.argv[2], 'utf8'))
const migrationVersion = process.argv[3]
const lifecycleVersion = process.argv[4]
assert.match(migrationVersion, /^\d{14}$/)
assert.match(lifecycleVersion, /^\d{14}$/)
const url = new URL(status.DB_URL)
assert.equal(url.protocol, 'postgresql:')
assert.ok(['localhost', '127.0.0.1'].includes(url.hostname))
assert.equal(url.username, 'postgres')
assert.equal(url.pathname, '/postgres')
assert.ok(url.port && !url.search)
url.hostname = '127.0.0.1'
const api = new URL(status.API_URL)
assert.equal(api.protocol, 'http:')
assert.ok(['localhost', '127.0.0.1'].includes(api.hostname))
assert.ok(api.port && !api.username && !api.password)
api.hostname = '127.0.0.1'
const clientKey = status.ANON_KEY ?? status.PUBLISHABLE_KEY
const adminKey = status.SERVICE_ROLE_KEY ?? status.SECRET_KEY
assert.ok(clientKey && adminKey, 'Local Supabase credentials unavailable')

function request(path, body, { admin = false, token, method = 'POST' } = {}) {
  const headers = { apikey: admin ? adminKey : clientKey, 'Content-Type': 'application/json' }
  const jwt = admin ? status.SERVICE_ROLE_KEY : token
  if (jwt) headers.Authorization = 'Bearer ' + jwt
  return fetch(new URL(path, api), {
    method,
    headers,
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(15000),
  })
}

async function createPlayer() {
  const username = 'p03-' + randomUUID()
  const email = username + '@example.com'
  const password = randomUUID()
  const created = await request(
    '/auth/v1/admin/users',
    {
      email,
      password,
      email_confirm: true,
      user_metadata: { username },
    },
    { admin: true }
  )
  assert.ok(created.ok, 'Fixture signup failed: ' + created.status)
  const login = await request('/auth/v1/token?grant_type=password', { email, password })
  assert.ok(login.ok, 'Fixture login failed: ' + login.status)
  const session = await login.json()
  assert.ok(session.user?.id && session.access_token, 'Missing fixture identity')
  return { id: session.user.id, jwt: session.access_token }
}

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

async function assertHp(value, max = 20, notes = 'retain') {
  const { rows } = await pool.query(
    `SELECT character.data_json, ARRAY(
       SELECT token.hp_current FROM public.tokens token
       WHERE token.character_id = character.id ORDER BY token.id
     ) AS token_hp, ARRAY(
       SELECT token.hp_max FROM public.tokens token
       WHERE token.character_id = character.id ORDER BY token.id
     ) AS token_max
     FROM public.characters character WHERE character.id = $1`,
    [character]
  )
  assert.deepEqual(rows, [
    {
      data_json: { hp: { current: value, max }, notes },
      token_hp: [value, value],
      token_max: [max, max],
    },
  ])
}

async function hpBroadcasts() {
  const { rows } = await pool.query(
    `SELECT topic, (payload->'record'->>'hp_current')::int AS hp
     FROM realtime.messages
     WHERE topic = ANY($1::text[]) AND event = 'UPDATE'
       AND payload->'record'->>'hp_current' IN ('6', '9', '10')
     ORDER BY topic, hp`,
    [scenes.map((scene) => 'tokens:' + scene)]
  )
  return rows
}

try {
  assert.deepEqual(
    (
      await pool.query('SELECT version FROM supabase_migrations.schema_migrations ORDER BY version')
    ).rows.map(({ version }) => version),
    ['20261206084554', '20261206084558', migrationVersion, lifecycleVersion]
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
  const { rows: migrationPrivileges } = await pool.query(`
    SELECT count(*)::int AS count,
      bool_and(NOT p.prosecdef
        AND NOT has_schema_privilege('authenticated', n.oid, 'USAGE')
        AND NOT has_function_privilege('authenticated', p.oid, 'EXECUTE')
        AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
        AND NOT has_function_privilege('service_role', p.oid, 'EXECUTE')) AS private
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname = 'dm_hp'
  `)
  assert.deepEqual(migrationPrivileges, [{ count: 10, private: true }])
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

  const [player, coowner, outsider] = await Promise.all([
    createPlayer(),
    createPlayer(),
    createPlayer(),
  ])
  await pool.query(
    "INSERT INTO public.campaign_members(campaign_id,user_id,role) VALUES ($1,$2,'player'),($1,$3,'player')",
    [campaign, player.id, coowner.id]
  )
  await pool.query('UPDATE public.tokens SET owner_id = $1 WHERE id = ANY($2::uuid[])', [
    player.id,
    tokens,
  ])
  await pool.query(
    'INSERT INTO public.token_owners(token_id,user_id,campaign_id,added_by) VALUES ($1,$2,$3,$4)',
    [tokens[1], coowner.id, campaign, owner]
  )

  const apply = (actor, index, amount, overrides = {}) =>
    request(
      '/rest/v1/rpc/p03_apply_token_hp',
      {
        p_token_id: tokens[index],
        p_scene_id: scenes[index],
        p_amount: amount,
        p_mode: 'damage',
        ...overrides,
      },
      { token: actor?.jwt }
    )
  for (const [actor, index, overrides] of [
    [outsider, 0],
    [coowner, 0],
    [player, 0, { p_scene_id: scenes[1] }],
  ]) {
    const response = await apply(actor, index, 1, overrides)
    assert.equal(response.status, 403)
    assert.equal((await response.json()).code, '42501')
  }
  const anon = await apply(null, 0, 1)
  assert.ok([401, 403, 404].includes(anon.status), 'Anonymous RPC must be denied')
  const stale = await apply(player, 0, 10, { p_mode: 'set', p_expected_hp: 20 })
  assert.ok(!stale.ok)
  assert.equal((await stale.json()).code, '40001')
  await assertHp(13)

  const locker = await pool.connect()
  let requests = []
  try {
    await locker.query('BEGIN')
    await locker.query('SELECT id FROM public.characters WHERE id = $1 FOR UPDATE', [character])
    requests = [apply(player, 0, 3), apply(coowner, 1, 4)]
    for (const pending of requests) pending.catch(() => {})
    let waiters = 0
    for (let attempt = 0; attempt < 80 && waiters !== 2; attempt++) {
      const { rows } = await pool.query(`
        SELECT count(*)::int AS count FROM pg_stat_activity
        WHERE wait_event_type = 'Lock' AND query LIKE '%p03_apply_token_hp%'
      `)
      waiters = rows[0].count
      if (waiters !== 2) await setTimeout(50)
    }
    assert.equal(waiters, 2, 'Both authenticated RPC calls must overlap on the character lock')
    await assertHp(13)
    assert.deepEqual(await hpBroadcasts(), [])
    await locker.query('COMMIT')
    const responses = await Promise.all(requests)
    const values = []
    for (const response of responses) {
      const body = await response.json()
      assert.ok(response.ok, 'Authenticated HP RPC failed: ' + (body.code ?? response.status))
      values.push(body)
    }
    values.sort((a, b) => a - b)
    assert.equal(values[0], 6)
    assert.ok([9, 10].includes(values[1]))
    await assertHp(6)
    assert.deepEqual(
      await hpBroadcasts(),
      scenes.flatMap((scene) => [6, values[1]].map((hp) => ({ topic: 'tokens:' + scene, hp })))
    )
  } finally {
    await locker.query('ROLLBACK')
    locker.release()
    await Promise.allSettled(requests)
  }
  await pool.query('DELETE FROM public.campaign_members WHERE campaign_id = $1 AND user_id = $2', [
    campaign,
    coowner.id,
  ])
  const removed = await apply(coowner, 1, 1)
  assert.equal(removed.status, 403)
  await assertHp(6)

  const master = await createPlayer()
  await pool.query("INSERT INTO public.campaigns(id,name,owner_id) VALUES ($1,'DM fixture',$2)", [
    id(8),
    master.id,
  ])
  await pool.query("INSERT INTO public.scenes(id,campaign_id,name) VALUES ($1,$2,'DM fixture')", [
    id(9),
    id(8),
  ])
  await pool.query(
    `
    INSERT INTO public.tokens(id,scene_id,campaign_id,name,hp_current,hp_max)
    VALUES ($1,$2,$3,'Standalone fixture',8,12)
  `,
    [id(10), id(9), id(8)]
  )
  const masterResult = await apply(master, 0, 3, {
    p_token_id: id(10),
    p_scene_id: id(9),
    p_mode: 'heal',
  })
  assert.equal(masterResult.status, 200)
  assert.equal(await masterResult.json(), 11)
  await assertHp(6)
  console.log(
    'Authenticated HP RPC: two overlapping player requests, committed Realtime events, role and scene denials, stale edit protection, and standalone DM healing'
  )

  await pool.query('UPDATE public.characters SET user_id = $1 WHERE id = $2', [
    player.id,
    character,
  ])
  const expected = { hp: { current: 6, max: 20 }, notes: 'retain' }
  const next = { hp: { current: 9, max: 22 }, notes: 'saved on sheet' }
  const sheet = (actor) =>
    request(
      '/rest/v1/rpc/p03_save_character_hp',
      {
        p_character_id: character,
        p_campaign_id: campaign,
        p_expected: expected,
        p_next: next,
      },
      { token: actor.jwt }
    )
  const deniedSheet = await sheet(outsider)
  assert.equal(deniedSheet.status, 403)
  const saved = await sheet(player)
  assert.equal(saved.status, 200)
  assert.equal(await saved.json(), true)
  await assertHp(9, 22, next.notes)
  const staleSheet = await sheet(player)
  assert.ok(!staleSheet.ok)
  assert.equal((await staleSheet.json()).code, '40001')

  const invalidSheet = { ...next, hp: { current: 'D101', max: 'D101' } }
  await pool.query('UPDATE public.characters SET data_json = $1 WHERE id = $2', [
    invalidSheet,
    character,
  ])
  const recover = () =>
    request(
      '/rest/v1/rpc/p03_save_character_hp',
      {
        p_character_id: character,
        p_campaign_id: campaign,
        p_expected: invalidSheet,
        p_next: next,
      },
      { token: player.jwt }
    )
  const disputed = await recover()
  assert.ok(!disputed.ok)
  assert.equal((await disputed.json()).code, '40001')
  await pool.query(
    'UPDATE public.tokens SET hp_current = NULL, hp_max = NULL WHERE character_id = $1',
    [character]
  )
  const repaired = await recover()
  assert.equal(repaired.status, 200)
  assert.equal(await repaired.json(), true)
  await assertHp(9, 22, next.notes)

  const { rows: guards } = await pool.query(`
    SELECT tgenabled FROM pg_trigger
    WHERE tgname IN ('p03_token_write_guard', 'p03_character_write_guard') ORDER BY tgname
  `)
  assert.deepEqual(guards, [{ tgenabled: 'D' }, { tgenabled: 'D' }])
  const enableGuards = await readFile(
    new URL('../../supabase/verification/enable_coordinated_hp_guards.sql', import.meta.url),
    'utf8'
  )
  const legacyHP = { current: 'unrecorded', max: 'unrecorded' }
  await pool.query(
    "UPDATE public.characters SET data_json = jsonb_set(data_json, '{hp}', $1) WHERE id = $2",
    [legacyHP, character]
  )
  await pool.query('UPDATE public.tokens SET hp_current = NULL, hp_max = NULL WHERE id = $1', [
    tokens[0],
  ])
  const preflight = await pool.connect()
  try {
    await assert.rejects(
      () => preflight.query(enableGuards),
      /Resolve linked token HP discrepancies/
    )
  } finally {
    await preflight.query('ROLLBACK')
    preflight.release()
  }
  const guardAfterFailure = await pool.query(`
    SELECT tgenabled FROM pg_trigger WHERE tgname = 'p03_token_write_guard'
  `)
  assert.deepEqual(guardAfterFailure.rows, [{ tgenabled: 'D' }])
  const snapshot = [
    { id: tokens[0], scene_id: scenes[0], hp_current: null, hp_max: null },
    { id: tokens[1], scene_id: scenes[1], hp_current: 9, hp_max: 22 },
  ]
  const repair = await pool.connect()
  try {
    await repair.query('BEGIN')
    await repair.query(
      await readFile(
        new URL('../../supabase/verification/reconcile_coordinated_hp.sql', import.meta.url),
        'utf8'
      )
    )
    const reconcile = (expectedHP, expectedTokens, current = 9) =>
      repair.query('SELECT pg_temp.p03_reconcile_linked_hp($1,$2,$3,$4,$5,$6) AS result', [
        character,
        campaign,
        expectedHP,
        JSON.stringify(expectedTokens),
        current,
        22,
      ])
    for (const [sheet, linked, current, code] of [
      [{}, snapshot, 9, '40001'],
      [legacyHP, snapshot.slice(1), 9, '40001'],
      [legacyHP, snapshot, 23, '22023'],
    ]) {
      await repair.query('SAVEPOINT before_repair')
      await assert.rejects(() => reconcile(sheet, linked, current), { code })
      await repair.query('ROLLBACK TO before_repair')
      await repair.query('RELEASE before_repair')
    }
    const { rows } = await reconcile(legacyHP, snapshot)
    assert.deepEqual(rows[0].result, {
      sheet_before: legacyHP,
      tokens_before: snapshot,
      sheet_after: next.hp,
      updated_tokens: 2,
    })
    await repair.query('COMMIT')
  } finally {
    await repair.query('ROLLBACK')
    repair.release()
  }
  await assertHp(9, 22, next.notes)
  console.log(
    'Legacy HP reconciliation: stale and invalid approvals denied, confirmed HP restored before guard activation'
  )
  await pool.query(enableGuards)
  const playerToken = { token: player.jwt, method: 'PATCH' }
  const forbiddenToken = await request(
    '/rest/v1/tokens?id=eq.' + tokens[0],
    { hp_current: 1 },
    playerToken
  )
  assert.equal(forbiddenToken.status, 403)
  assert.equal((await forbiddenToken.json()).code, '42501')
  const forbiddenSheet = await request(
    '/rest/v1/characters?id=eq.' + character,
    { data_json: expected },
    playerToken
  )
  assert.equal(forbiddenSheet.status, 403)
  assert.equal((await forbiddenSheet.json()).code, '42501')
  const legacy = await pool.query(`
    SELECT has_function_privilege('authenticated',
      'public.apply_token_hp_atomic(uuid,uuid,integer,text,integer)', 'EXECUTE') AS callable
  `)
  assert.equal(legacy.rows[0].callable, false)
  const move = await request('/rest/v1/tokens?id=eq.' + tokens[0], { x: 8 }, playerToken)
  assert.equal(move.status, 204)
  assert.equal(
    (await pool.query('SELECT x FROM public.tokens WHERE id = $1', [tokens[0]])).rows[0].x,
    8
  )
  const notesOnly = { ...next, notes: 'updated without changing HP' }
  const note = await request(
    '/rest/v1/rpc/update_character_data_cas',
    {
      p_character_id: character,
      p_campaign_id: campaign,
      p_expected: next,
      p_next: notesOnly,
    },
    { token: player.jwt }
  )
  assert.equal(note.status, 200)
  assert.equal(await note.json(), true)
  await assertHp(9, 22, notesOnly.notes)

  await pool.query('UPDATE public.campaigns SET owner_id = $1 WHERE id = $2', [master.id, campaign])
  await pool.query(
    `
    INSERT INTO public.characters(id,campaign_id,user_id,name,data_json)
    VALUES ($1,$2,$3,'Second fixture','{"hp":{"current":4,"max":12}}')
  `,
    [id(11), campaign, master.id]
  )
  const create = (user, target) =>
    request(
      '/rest/v1/rpc/p03_create_token',
      {
        p_scene_id: scenes[0],
        p_token: {
          name: 'Linked fixture',
          character_id: target,
          owner_id: outsider.id,
          x: 3,
          y: 4,
          hp_current: 1,
          hp_max: 2,
        },
      },
      { token: user.jwt }
    )
  assert.equal((await create(player, id(11))).status, 403)
  const lifecycleLocker = await pool.connect()
  let lifecycleRequests = []
  let created
  try {
    await lifecycleLocker.query('BEGIN')
    await lifecycleLocker.query('SELECT id FROM public.characters WHERE id = $1 FOR UPDATE', [
      character,
    ])
    lifecycleRequests = [create(player, character), apply(player, 0, 3)]
    for (const pending of lifecycleRequests) pending.catch(() => {})
    let waiting = 0
    for (let attempt = 0; attempt < 80 && waiting !== 2; attempt++) {
      const { rows } = await pool.query(`
        SELECT count(*)::int AS count FROM pg_stat_activity
        WHERE wait_event_type = 'Lock' AND query ~ 'p03_(create_token|apply_token_hp)'
      `)
      waiting = rows[0].count
      if (waiting !== 2) await setTimeout(50)
    }
    assert.equal(waiting, 2, 'The token insert and damage must overlap on the character lock')
    await assertHp(9, 22, notesOnly.notes)
    await lifecycleLocker.query('COMMIT')
    const responses = await Promise.all(lifecycleRequests)
    created = responses[0]
    assert.equal(responses[1].status, 200)
    assert.equal(await responses[1].json(), 6)
  } finally {
    await lifecycleLocker.query('ROLLBACK')
    lifecycleLocker.release()
    await Promise.allSettled(lifecycleRequests)
  }
  assert.equal(created.status, 200)
  const linkedId = await created.json()
  const readLink = async () =>
    (
      await pool.query(
        `
    SELECT character_id, owner_id, hp_current, hp_max FROM public.tokens WHERE id = $1
  `,
        [linkedId]
      )
    ).rows
  assert.deepEqual(await readLink(), [
    { character_id: character, owner_id: player.id, hp_current: 6, hp_max: 22 },
  ])
  const changeLink = (user, from, to, remove = false) =>
    request(
      '/rest/v1/rpc/p03_change_token_link',
      {
        p_token_id: linkedId,
        p_scene_id: scenes[0],
        p_expected_character_id: from,
        p_character_id: to,
        p_delete: remove,
      },
      { token: user.jwt }
    )
  assert.equal((await changeLink(player, character, id(11))).status, 403)
  assert.equal((await changeLink(master, character, id(11))).status, 200)
  assert.deepEqual(await readLink(), [
    { character_id: id(11), owner_id: player.id, hp_current: 4, hp_max: 12 },
  ])
  const staleLink = await changeLink(master, character, null)
  assert.ok(!staleLink.ok)
  assert.equal((await staleLink.json()).code, '40001')
  assert.equal((await changeLink(master, id(11), null)).status, 200)
  assert.deepEqual(await readLink(), [
    { character_id: null, owner_id: player.id, hp_current: 4, hp_max: 12 },
  ])
  assert.equal((await changeLink(master, null, character)).status, 200)
  assert.equal((await changeLink(master, character, null, true)).status, 200)
  assert.deepEqual(await readLink(), [])
  await assertHp(6, 22, notesOnly.notes)
  console.log(
    'Token lifecycle: authorized creation, relink, unlink and deletion; legacy HP writes blocked with guards enabled'
  )

  await pool.query(
    await readFile(
      new URL('../../supabase/verification/revert_coordinated_hp.sql', import.meta.url),
      'utf8'
    )
  )
  const { rows: rollback } = await pool.query(`
    SELECT to_regnamespace('dm_hp') AS helpers,
      to_regprocedure('public.p03_apply_token_hp(uuid,uuid,integer,text,integer)') AS token_rpc,
      to_regprocedure('public.p03_save_character_hp(uuid,uuid,jsonb,jsonb)') AS sheet_rpc,
      to_regprocedure('public.p03_create_token(uuid,jsonb)') AS create_rpc,
      has_function_privilege('authenticated',
        'public.apply_token_hp_atomic(uuid,uuid,integer,text,integer)', 'EXECUTE') AS legacy_callable
  `)
  assert.deepEqual(rollback, [
    { helpers: null, token_rpc: null, sheet_rpc: null, create_rpc: null, legacy_callable: true },
  ])
  await assertHp(6, 22, notesOnly.notes)
  console.log(
    'Versioned HP migration: authenticated sheet save, stale and foreign save denial, and rollback verified'
  )
} finally {
  await pool.end()
}
