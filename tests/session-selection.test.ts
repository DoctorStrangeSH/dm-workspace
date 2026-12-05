import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'
import type { ReactElement } from 'react'
import * as react from 'react'
import * as jsx from 'react/jsx-runtime'
import ts from 'typescript'

type Selection = { chapter?: string | string[]; scene?: string | string[] }
const source = ts.transpileModule(
  readFileSync(new URL('../src/app/campaign/[id]/session/page.tsx', import.meta.url), 'utf8'),
  {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2022,
      jsx: ts.JsxEmit.ReactJSX,
    },
  }
).outputText

async function renderSession(
  selection: Selection,
  options: { empty?: boolean; hasActiveScene?: boolean } = {}
) {
  const chapters = options.empty ? [] : [{ id: 'first-chapter' }, { id: 'next-chapter' }]
  const scenes = options.empty
    ? []
    : [
        { id: 'first-scene', is_active: false },
        { id: 'next-scene', is_active: options.hasActiveScene ?? true },
      ]
  const tokenReads: string[] = []
  function from(table: string) {
    const query = {
      select: () => query,
      eq: () => query,
      order: () => ({ data: table === 'chapters' ? chapters : [] }),
    }
    return query
  }
  const imports: Record<string, unknown> = {
    react,
    'react/jsx-runtime': jsx,
    'next/server': { connection: async () => {} },
    'next/navigation': {},
    '@/lib/supabase/server': {
      createClient: async () => ({
        auth: { getUser: async () => ({ data: { user: { id: 'dm' } } }) },
        from,
      }),
    },
    '@/lib/queries/access': {
      getCampaignAccess: async () => ({ campaign: {}, isDm: true, isMember: true }),
    },
    '@/lib/queries/chapter-entities': { getChapterEntitySuggestions: async () => [] },
    '@/lib/queries/campaigns': { getCampaignMemberSummaries: async () => [] },
    '@/lib/queries/summon': { getPendingSummonRequests: async () => [] },
    '@/lib/queries/scenes': { getScenes: async () => scenes },
    '@/lib/queries/tokens': {
      getSceneTokens: async (sceneId: string) => {
        tokenReads.push(sceneId)
        return []
      },
    },
    '@/lib/queries/initiative': { getInitiative: async () => [] },
    '@/lib/queries/fog': { getFogAreas: async () => [] },
    '@/lib/queries/walls': { getSceneWalls: async () => [] },
    '@/lib/queries/token-owners': { getTokenOwners: async () => [] },
    '@/lib/queries/messages': { getCampaignMessages: async () => [] },
    './session-chapter-panel': { SessionChapterPanel: 'chapter-panel' },
    './session-scene-panel': { SessionScenePanel: 'scene-panel' },
    './session-chat-panel': { SessionChatPanel: 'chat-panel' },
  }

  const exports: { default?: (input: unknown) => Promise<ReactElement> } = {}
  new Function('require', 'exports', source)((name: string) => {
    assert.ok(name in imports, `Unexpected external dependency ${name}`)
    return imports[name]
  }, exports)
  assert.ok(exports.default)
  const page = await exports.default({
    params: Promise.resolve({ id: 'campaign' }),
    searchParams: Promise.resolve(selection),
  })
  type Panel = ReactElement<{
    activeChapter?: { id: string } | null
    activeScene?: { id: string } | null
  }>
  type Column = ReactElement<{ children: ReactElement<{ children: Panel }> }>
  const [chapter, scene] = (page.props as { children: Column[] }).children
  const chapterProps = chapter.props.children.props.children.props
  const sceneProps = scene.props.children.props.children.props
  return {
    chapter: chapterProps.activeChapter?.id ?? null,
    scene: sceneProps.activeScene?.id ?? null,
    tokenReads,
  }
}

test('stale session links load the first chapter and the active scene', async () => {
  assert.deepEqual(await renderSession({ chapter: 'old-chapter', scene: 'old-scene' }), {
    chapter: 'first-chapter',
    scene: 'next-scene',
    tokenReads: ['next-scene'],
  })
})

test('a valid choice keeps its priority and an invalid choice falls back independently', async () => {
  assert.deepEqual(await renderSession({ chapter: 'next-chapter', scene: '' }), {
    chapter: 'next-chapter',
    scene: 'next-scene',
    tokenReads: ['next-scene'],
  })
  assert.deepEqual(
    await renderSession({ chapter: ['next-chapter', 'first-chapter'], scene: 'first-scene' }),
    {
      chapter: 'first-chapter',
      scene: 'first-scene',
      tokenReads: ['first-scene'],
    }
  )
})

test('a campaign without an active scene opens the first scene', async () => {
  assert.deepEqual(await renderSession({}, { hasActiveScene: false }), {
    chapter: 'first-chapter',
    scene: 'first-scene',
    tokenReads: ['first-scene'],
  })
})

test('empty campaigns keep both panels empty without querying a scene ID', async () => {
  assert.deepEqual(
    await renderSession({ chapter: 'old-chapter', scene: 'old-scene' }, { empty: true }),
    {
      chapter: null,
      scene: null,
      tokenReads: [],
    }
  )
})
