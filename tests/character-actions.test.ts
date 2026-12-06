import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'
import ts from 'typescript'
import * as types from '../src/lib/types'
import * as level from '../src/lib/dnd/level-up'
import * as hp from '../src/lib/dnd/character-hp'
import * as identity from '../src/lib/dnd/character-identity-patch'
import * as classes from '../src/lib/dnd/srd-class-utils'
import * as constants from '../src/lib/dnd/constants'
import * as coordinatedHP from '../src/lib/actions/coordinated-hp'
import { srdClassToClassInfo, srdSpeciesToRaceInfo } from '../src/lib/dnd/srd-adapter'
import { buildCharacterData } from '../src/lib/dnd/character-builder'

// Execute the actual action module with a recording database boundary, not a parallel copy of it.
const source = ts.transpileModule(
  readFileSync(new URL('../src/lib/actions/characters.ts', import.meta.url), 'utf8'),
  { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } }
).outputText
function rig(
  data: unknown = { ...types.createEmptyCharacterData(), class: 'fighter' },
  authorized = true,
  changed = true,
  coordinated = false
) {
  const writes: { kind: string; args: unknown }[] = []
  const events: string[] = []
  const reads = {
    select: () => reads,
    eq: () => reads,
    single: async () => ({
      data: { user_id: 'owner', data_json: data, name: 'Test', updated_at: 'reviewed-version' },
    }),
  }
  const db = {
    auth: { getUser: async () => ({ data: { user: authorized ? { id: 'owner' } : null } }) },
    from: () => ({
      ...reads,
      insert: (args: unknown) => {
        writes.push({ kind: 'insert', args })
        return { select: () => ({ single: async () => ({ data: { id: 'new' }, error: null }) }) }
      },
    }),
    rpc: async (name: string, args: unknown) => {
      writes.push({ kind: name, args })
      return { data: changed, error: null }
    },
  }
  const imports: Record<string, unknown> = {
    '@/lib/supabase/server': { createClient: async () => db },
    'next/cache': { revalidatePath: () => events.push('revalidate') },
    '@/lib/queries/access': { getCampaignAccess: async () => ({ isMember: true, isDm: false }) },
    '@/lib/types': types,
    '@/lib/dnd/level-up': level,
    '@/lib/dnd/character-hp': hp,
    '@/lib/dnd/character-identity-patch': identity,
    '@/lib/dnd/srd-class-utils': classes,
    '@/lib/dnd/constants': constants,
    './coordinated-hp': { ...coordinatedHP, coordinatedHPEnabled: () => coordinated },
    './logs': { logEvent: async () => events.push('log') },
  }
  const exports: Record<string, unknown> = {}
  new Function('require', 'exports', source)((name: string) => {
    assert.ok(name in imports, `unexpected real dependency: ${name}`)
    return imports[name]
  }, exports)
  return { actions: exports as typeof import('../src/lib/actions/characters'), writes, events }
}

test('explicit repair checks the sheet version and writes through the atomic HP API', async () => {
  const data = {
    ...types.createEmptyCharacterData(),
    hp: { current: 'D101', max: 'D101', temp: 3 },
  }
  const values = { current: 7, max: 10, temp: 3 }
  const r = rig(data)
  assert.ok('error' in (await r.actions.repairCharacterHP('character', 'campaign', 'old', values)))
  assert.deepEqual(r.writes, [])
  assert.deepEqual(
    await r.actions.repairCharacterHP('character', 'campaign', 'reviewed-version', values),
    { success: true }
  )
  assert.deepEqual(r.writes, [
    {
      kind: 'p03_save_character_hp',
      args: {
        p_character_id: 'character',
        p_campaign_id: 'campaign',
        p_expected: data,
        p_next: { ...data, hp: values },
      },
    },
  ])
})

test('create/full JSON/manual HP actions reject corrupt HP before INSERT or RPC', async () => {
  for (const invalid of [
    null,
    {},
    { current: '10', max: 10 },
    { current: 11, max: 10 },
    { current: 0, max: -1 },
    { current: 1, max: 10, temp: NaN },
  ]) {
    const r = rig()
    const data = {
      ...types.createEmptyCharacterData(),
      class: 'fighter',
      hp: invalid,
    } as types.CharacterData
    assert.ok('error' in (await r.actions.createCharacter('campaign', 'Name', data)))
    assert.ok(
      'error' in
        (await r.actions.updateCharacter('character', 'campaign', {
          data_json: data,
          expected_data_json: types.createEmptyCharacterData(),
        }))
    )
    assert.equal(r.writes.length, 0)
    assert.equal(r.events.length, 0)
  }
  for (const patch of [
    null,
    [],
    { current: NaN },
    { current: 1.5 },
    { current: -1 },
    { temp: '5' },
  ]) {
    const r = rig()
    assert.ok(
      'error' in
        (await r.actions.updateCharacterHP('character', 'campaign', patch as { current: number }))
    )
    assert.equal(r.writes.length, 0)
  }
})

test('valid creation/full JSON writes stay available, while unrelated saves cannot carry corrupt HP', async () => {
  const data = { ...types.createEmptyCharacterData(), class: 'fighter' }
  const r = rig(data)
  assert.deepEqual(await r.actions.createCharacter('campaign', 'Name', data), {
    success: true,
    characterId: 'new',
  })
  const next = { ...data, notes: 'edited' }
  assert.deepEqual(
    await r.actions.updateCharacter('character', 'campaign', {
      data_json: next,
      expected_data_json: data,
    }),
    { success: true }
  )
  assert.equal(r.writes[0].kind, 'insert')
  assert.deepEqual(r.writes[1], {
    kind: 'update_character_data_cas',
    args: {
      p_character_id: 'character',
      p_campaign_id: 'campaign',
      p_expected: data,
      p_next: next,
    },
  })
  const broken = rig({ ...data, hp: { current: 1 } })
  assert.ok(
    'error' in (await broken.actions.addSpell('character', 'campaign', { name: 'Test', level: 1 }))
  )
  assert.deepEqual(broken.writes, [])
})

test('valid manual HP retains original JSON as CAS expected; save failures do not report success', async () => {
  const data = { ...types.createEmptyCharacterData(), class: 'fighter', notes: 'keep' }
  const before = structuredClone(data)
  const r = rig(data)
  assert.deepEqual(await r.actions.updateCharacterHP('character', 'campaign', { current: 5 }), {
    success: true,
  })
  assert.deepEqual(r.writes, [
    {
      kind: 'update_character_data_cas',
      args: {
        p_character_id: 'character',
        p_campaign_id: 'campaign',
        p_expected: before,
        p_next: { ...before, hp: { ...before.hp, current: 5 } },
      },
    },
  ])
  assert.deepEqual(data, before)
  const stale = rig(data, true, false)
  assert.ok(
    'error' in (await stale.actions.updateCharacterHP('character', 'campaign', { current: 5 }))
  )
  assert.equal(stale.events.length, 0)
})

test('coordinated sheet HP uses the versioned RPC with the original snapshot', async () => {
  const data = { ...types.createEmptyCharacterData(), class: 'fighter', notes: 'keep' }
  const r = rig(data, true, true, true)
  assert.deepEqual(await r.actions.updateCharacterHP('character', 'campaign', { current: 5 }), {
    success: true,
  })
  assert.deepEqual(r.writes, [
    {
      kind: 'p03_save_character_hp',
      args: {
        p_character_id: 'character',
        p_campaign_id: 'campaign',
        p_expected: data,
        p_next: { ...data, hp: { ...data.hp, current: 5 } },
      },
    },
  ])
})

test('level-up malformed requests and saved state produce no RPC, log or revalidation', async () => {
  for (const options of [
    null,
    {},
    { hpMethod: 'other' },
    { hpMethod: 'average', abilityChanges: { str: 100 } },
  ]) {
    const r = rig()
    assert.ok(
      'error' in
        (await r.actions.levelUp(
          'character',
          'campaign',
          options as Parameters<typeof r.actions.levelUp>[2]
        ))
    )
    assert.equal(r.writes.length, 0)
    assert.equal(r.events.length, 0)
  }
  const r = rig({
    ...types.createEmptyCharacterData(),
    class: 'fighter',
    hp: { current: '10', max: '10' },
  })
  assert.ok('error' in (await r.actions.levelUp('character', 'campaign', { hpMethod: 'average' })))
  assert.equal(r.writes.length, 0)
})

test('valid level-up uses CAS once, preserves unrelated data, and logs only after successful save', async () => {
  const data = { ...types.createEmptyCharacterData(), class: 'fighter', notes: 'keep' }
  const r = rig(data)
  assert.deepEqual(await r.actions.levelUp('character', 'campaign', { hpMethod: 'average' }), {
    success: true,
    newLevel: 2,
    hpGain: 6,
  })
  assert.equal(r.writes.length, 1)
  const args = r.writes[0].args as { p_expected: unknown; p_next: types.CharacterData }
  assert.deepEqual(args.p_expected, data)
  assert.equal(args.p_next.hp.max, 16)
  assert.equal(args.p_next.notes, 'keep')
  assert.deepEqual(r.events, ['log', 'revalidate'])
  const stale = rig(data, true, false)
  assert.ok(
    'error' in (await stale.actions.levelUp('character', 'campaign', { hpMethod: 'average' }))
  )
  assert.deepEqual(stale.events, [])
  const denied = rig(data, false)
  assert.ok(
    'error' in (await denied.actions.levelUp('character', 'campaign', { hpMethod: 'average' }))
  )
  assert.equal(denied.writes.length, 0)
})

test('SRD sorcerer creation reaches INSERT with numeric 8 HP; former D62 payload is rejected', async () => {
  const data = buildCharacterData({
    name: 'Holmes',
    level: 1,
    race: srdSpeciesToRaceInfo({ key: 'srd-2024_human', name: 'Human', name_ru: null, data: {} }),
    class: srdClassToClassInfo({
      key: 'srd-2024_sorcerer',
      name: 'Sorcerer',
      name_ru: null,
      data: { hit_die: 'D6' },
    }),
    background: constants.BACKGROUNDS.find((bg) => bg.slug === 'entertainer')!,
    baseAbilities: { str: 15, dex: 14, con: 15, int: 8, wis: 10, cha: 8 },
    chosenSkills: ['arcana', 'nature'],
  })
  const r = rig()
  assert.deepEqual(await r.actions.createCharacter('campaign', 'Holmes', data), {
    success: true,
    characterId: 'new',
  })
  assert.equal(r.writes.length, 1)
  const inserted = r.writes[0].args as { data_json: types.CharacterData }
  assert.deepEqual(inserted.data_json.hp, { current: 8, max: 8, temp: 0 })
  const broken = rig()
  const corrupt = {
    ...data,
    hp: { current: 'D62', max: 'D62', temp: 0 },
  } as unknown as types.CharacterData
  assert.ok('error' in (await broken.actions.createCharacter('campaign', 'Holmes', corrupt)))
  assert.deepEqual(broken.writes, [])
})

test('creation canonicalizes supported SRD classes before spellcasting setup without mutating caller data', async () => {
  for (const cls of constants.CLASSES) {
    const data = {
      ...types.createEmptyCharacterData(),
      class: 'srd-2024_' + cls.slug,
      notes: 'keep',
    }
    const before = structuredClone(data)
    const r = rig()
    assert.deepEqual(await r.actions.createCharacter('campaign', 'Name', data), {
      success: true,
      characterId: 'new',
    })
    const inserted = (r.writes[0].args as { data_json: types.CharacterData }).data_json
    assert.equal(inserted.class, cls.slug)
    assert.equal(inserted.spellcastingAbility, constants.getSpellcastingAbility(cls.slug))
    assert.deepEqual(inserted.hp, data.hp)
    assert.equal(inserted.notes, 'keep')
    assert.deepEqual(data, before)
  }
})

test('creation refuses missing/unknown/subclass-only class identities and incompatible subclasses', async () => {
  for (const cls of ['', 'srd-2024_champion', 'unknown', null, 12]) {
    const data = { ...types.createEmptyCharacterData(), class: cls } as types.CharacterData
    const r = rig()
    assert.ok('error' in (await r.actions.createCharacter('campaign', 'Name', data)))
    assert.deepEqual(r.writes, [])
    assert.deepEqual(r.events, [])
  }
  const bad = rig()
  assert.ok(
    'error' in
      (await bad.actions.createCharacter('campaign', 'Name', {
        ...types.createEmptyCharacterData(),
        class: 'srd-2024_sorcerer',
        subclass: 'srd-2024_champion',
      }))
  )
  assert.deepEqual(bad.writes, [])
  const good = rig()
  assert.deepEqual(
    await good.actions.createCharacter('campaign', 'Name', {
      ...types.createEmptyCharacterData(),
      class: 'srd-2024_sorcerer',
      subclass: 'srd-2024_draconic-sorcery',
    }),
    { success: true, characterId: 'new' }
  )
  const saved = (good.writes[0].args as { data_json: types.CharacterData }).data_json
  assert.equal(saved.class, 'sorcerer')
  assert.equal(saved.subclass, 'srd-2024_draconic-sorcery')
})

test('long rest rejects corrupt original HP before resetting current/temp or writing', async () => {
  for (const invalid of [
    undefined,
    null,
    {},
    { current: 'D62', max: 8 },
    { max: 8 },
    { current: 0, max: 8, temp: -1 },
    { current: 0, max: 0 },
  ]) {
    const data = { ...types.createEmptyCharacterData(), class: 'sorcerer', hp: invalid }
    const before = structuredClone(data)
    const r = rig(data)
    assert.deepEqual(await r.actions.longRest('character', 'campaign'), { error: hp.INVALID_HP })
    assert.deepEqual(r.writes, [])
    assert.deepEqual(r.events, [])
    assert.deepEqual(data, before)
  }
})

test('valid long rest retains original CAS expectation and refuses a stale write', async () => {
  const data = {
    ...types.createEmptyCharacterData(),
    class: 'sorcerer',
    hp: { current: 1, max: 8 },
    spellSlots: { 1: { current: 0, max: 2 } },
    notes: 'keep',
  }
  const r = rig(data)
  assert.deepEqual(await r.actions.longRest('character', 'campaign'), { success: true })
  assert.deepEqual(r.writes, [
    {
      kind: 'update_character_data_cas',
      args: {
        p_character_id: 'character',
        p_campaign_id: 'campaign',
        p_expected: data,
        p_next: {
          ...data,
          hp: { current: 8, max: 8, temp: 0 },
          spellSlots: { 1: { current: 2, max: 2 } },
          deathSaves: { successes: 0, failures: 0, stabilized: false },
        },
      },
    },
  ])
  const stale = rig(data, true, false)
  assert.ok('error' in (await stale.actions.longRest('character', 'campaign')))
  assert.deepEqual(stale.events, [])
  const unauthorized = rig(data, false)
  assert.ok('error' in (await unauthorized.actions.longRest('character', 'campaign')))
  assert.deepEqual(unauthorized.writes, [])
})

test('identity action sends only canonical class/subclass, preserving caller HP and every other field', async () => {
  const data = {
    ...types.createEmptyCharacterData(),
    class: 'sorcerer',
    subclass: 'srd-2024_draconic-sorcery',
    notes: 'keep',
    hp: { current: 'D62', max: 'D62', temp: 0 },
    inventory: [{ id: 'kept' }],
    spells: [{ id: 'kept-spell' }],
  }
  const before = structuredClone(data)
  const r = rig(data)
  assert.deepEqual(
    await r.actions.updateCharacterIdentityAtomic(
      'character',
      'campaign',
      'srd-2024_fighter',
      'srd-2024_champion'
    ),
    { success: true }
  )
  assert.deepEqual(r.writes, [
    {
      kind: 'update_character_identity_atomic',
      args: {
        p_character_id: 'character',
        p_campaign_id: 'campaign',
        p_class: 'fighter',
        p_subclass: 'srd-2024_champion',
      },
    },
  ])
  assert.deepEqual(data, before)
  assert.deepEqual(r.events, ['revalidate'])
  const removal = rig(data)
  assert.deepEqual(
    await removal.actions.updateCharacterIdentityAtomic('character', 'campaign', 'sorcerer'),
    { success: true }
  )
  assert.deepEqual(removal.writes, [
    {
      kind: 'update_character_identity_atomic',
      args: {
        p_character_id: 'character',
        p_campaign_id: 'campaign',
        p_class: 'sorcerer',
        p_subclass: null,
      },
    },
  ])
})

test('identity action denies incompatible pairs and unauthenticated callers, and does not report a failed write as success', async () => {
  for (const [nextClass, subclass] of [
    ['wizard', 'srd-2024_champion'],
    ['srd-2024_champion', undefined],
    ['', undefined],
  ]) {
    const r = rig()
    assert.ok(
      'error' in
        (await r.actions.updateCharacterIdentityAtomic(
          'character',
          'campaign',
          nextClass!,
          subclass
        ))
    )
    assert.deepEqual(r.writes, [])
    assert.deepEqual(r.events, [])
  }
  const denied = rig(undefined, false)
  assert.ok(
    'error' in
      (await denied.actions.updateCharacterIdentityAtomic('character', 'campaign', 'wizard'))
  )
  assert.deepEqual(denied.writes, [])
  const failed = rig(undefined, true, false)
  assert.ok(
    'error' in
      (await failed.actions.updateCharacterIdentityAtomic('character', 'campaign', 'wizard'))
  )
  assert.equal(failed.writes.length, 1)
  assert.deepEqual(failed.events, [])
})
