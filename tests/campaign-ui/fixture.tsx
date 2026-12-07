import { GeneratorsClient } from '../../src/app/campaign/[id]/generators/generators-client'
import LoginPage from '../../src/app/(auth)/login/page'
import SignupPage from '../../src/app/(auth)/signup/page'
import { JoinCampaignForm } from '../../src/app/join/[code]/join-campaign-form'
import { SessionScenePanel } from '../../src/app/campaign/[id]/session/session-scene-panel'
import SceneView from '../../src/app/campaign/[id]/scenes/[sceneId]/scene-view'
import InitiativeSyncFixture from './initiative-sync-fixture'
import { mapScene, mapTokens, mapInitiative, battleTokens, battleInitiative } from './maps-data'
import { createRoot } from 'react-dom/client'
import CampaignCard from '../../src/app/dashboard/campaign-card'
import CreateCampaignButton from '../../src/app/dashboard/create-campaign-button'
import { AppShell } from '../../src/components/app-shell'
import { campaignFixtures } from './campaigns-data'
import { useEffect, useState } from 'react'
import { I18nProvider, useI18n } from '../../src/lib/i18n'
import { ToastProvider } from '../../src/components/toast/toast-provider'
import { DmScreenProvider } from '../../src/app/campaign/[id]/dm-screen/dm-screen-context'
import { CampaignShell } from '../../src/app/campaign/[id]/campaign-tools'
import { CampaignHeader } from '../../src/app/campaign/[id]/campaign-header'
import CampaignSidebar from '../../src/app/campaign/[id]/campaign-sidebar'
import { MobileBottomNav } from '../../src/components/mobile-bottom-nav'
import { LangToggle } from '../../src/components/ui/lang-toggle'
import ThemeToggle from '../../src/components/theme-toggle'
import { ThemeProvider } from '../../src/lib/hooks/use-theme'
import { SessionModeToggle } from '../../src/app/campaign/[id]/session-mode-toggle'
import CampaignOverview from '../../src/app/campaign/[id]/campaign-overview'
import ChapterEditor from '../../src/app/campaign/[id]/chapters/[chapterId]/chapter-editor'
import { overviewStats } from './overview-data'
import CommandPaletteWrapper from '../../src/app/campaign/[id]/command-palette/command-palette-wrapper'
import DmScreen from '../../src/app/campaign/[id]/dm-screen/dm-screen'
import ChatPanel from '../../src/app/campaign/[id]/chat/chat-panel'
import { SessionModeLayout } from '../../src/app/campaign/[id]/session/session-mode-layout'
import { SessionChapterPanel } from '../../src/app/campaign/[id]/session/session-chapter-panel'
import { SessionChatPanel } from '../../src/app/campaign/[id]/session/session-chat-panel'
import WizardStep1 from '../../src/app/campaign/[id]/characters/new/wizard-step-1'
import CharacterSheet from '../../src/app/campaign/[id]/characters/[characterId]/character-sheet'
import {
  createEmptyCharacterData,
  type Chapter,
  type Character,
  type Entity,
  type SessionWithRsvp,
  type CampaignWithRole,
  type SummonRequestWithRequester,
} from '../../src/lib/types'
import CharacterWizard from '../../src/app/campaign/[id]/characters/new/character-wizard'
import ScenesClient from '../../src/app/campaign/[id]/scenes/scenes-client'
import ChapterStartGuide from '../../src/app/campaign/[id]/chapters/chapter-start-guide'
import { characterClassName, characterSpeciesName } from '../../src/lib/dnd/character-display-names'
import './mocks'
import { catalogPage, referencePage } from './mocks'
import SpellsClient from '../../src/app/campaign/[id]/spells/spells-client'
import BestiaryClient from '../../src/app/campaign/[id]/bestiary/bestiary-client'
import { SessionsClient } from '../../src/app/campaign/[id]/sessions/sessions-client'
import { sessionFixtures } from './sessions-data'
import ItemsClient from '../../src/app/campaign/[id]/items/items-client'
import EntitiesWorkspace from '../../src/app/campaign/[id]/entities/entities-workspace'
import { questJournalFixtures } from './quest-journal-data'
import EntityDataForm from '../../src/app/campaign/[id]/entities/[entityId]/entity-data-form'

const query = new URLSearchParams(location.search)
document.cookie = `dm-lang=${query.get('lang') === 'en' ? 'en' : 'ru'}; path=/`
document.documentElement.dataset.theme = query.get('theme') === 'light' ? 'light' : 'dark'

const sessionChapter: Chapter = {
  id: 'observatory',
  campaign_id: 'test',
  title: 'Обсерватория',
  content_md:
    '## У входа\n\n- Осмотреть **печать**\n- Открыть ворота\n\n[Квест](/campaign/test/entities/quest)',
  order_index: 0,
  is_visible_to_players: false,
  created_at: '2026-10-29T07:00:00Z',
  updated_at: '2026-10-29T07:00:00Z',
}

const hpFixtures: Record<string, unknown> = {
  missing: undefined,
  null: null,
  empty: {},
  string: { current: 'D62', max: 'D62', temp: 0 },
  object: { current: {}, max: 8 },
  partial: { current: 0 },
  over: { current: 9, max: 8 },
  temp: { current: 0, max: 8, temp: -1 },
  valid: { current: 4, max: 8, temp: 2 },
  legacy: { current: 4, max: 8 },
  zero: { current: 0, max: 8 },
}
const fixtureCharacter = {
  id: 'offline-character',
  campaign_id: 'test',
  user_id: 'self',
  name: 'Holmes',
  data_json: {
    ...createEmptyCharacterData(),
    class: query.has('prefixed') ? 'srd-2024_sorcerer' : 'sorcerer',
    ...(query.has('subclass') ? { subclass: 'srd-2024_draconic-sorcery' } : {}),
    race: 'human',
    ...(query.get('library') === 'populated'
      ? {
          inventory: [
            {
              id: 'moonblade',
              name: 'Лунный клинок Moonblade',
              quantity: 1,
              weight: 3,
              equipped: true,
              itemType: 'weapon',
              rarity: 'rare',
              notes: 'Светится в темноте',
            },
            {
              id: 'cloak',
              name: 'Плащ странника с очень длинным названием и узором древних звёзд',
              quantity: 1,
              weight: 2,
              equipped: true,
              attuned: true,
              itemType: 'wondrous',
              rarity: 'uncommon',
            },
            {
              id: 'potion',
              name: 'Лечебное зелье Healing potion',
              quantity: 3,
              weight: 0.5,
              itemType: 'consumable',
              rarity: 'common',
            },
            {
              id: 'rope',
              name: 'Верёвка Rope',
              quantity: 1,
              weight: 10,
              notes: 'Наследованный предмет без метаданных',
            },
          ],
          spells: [
            {
              id: 'light',
              name: 'Свет Light',
              level: 0,
              school: 'evocation',
              description: 'Светящийся предмет',
              prepared: true,
            },
            {
              id: 'shield',
              name: 'Щит Shield',
              level: 1,
              school: 'abjuration',
              description: 'Защитный барьер',
              prepared: true,
            },
            {
              id: 'identify',
              name: 'Опознание Identify',
              level: 1,
              school: 'divination',
              description: 'Определяет свойства предмета',
              ritual: true,
            },
            {
              id: 'misty',
              name: 'Туманный шаг Misty step с очень длинным названием',
              level: 2,
              school: 'conjuration',
              description: 'Телепортация',
              prepared: true,
            },
          ],
          spellSlots: { 1: { current: 0, max: 4 }, 2: { current: 2, max: 2 } },
        }
      : {}),
    ...(query.has('workspace')
      ? {
          attacks: [
            { name: 'Longsword', bonus: 5, damage: '1d8+3', notes: 'Versatile weapon' },
            { name: 'Complex', bonus: 2, damage: '1d8+1d4' },
          ],
          features: ['Second Wind: recover hit points using your class rules.'],
          traits: ['Darkvision'],
          spellcastingAbility: 'cha',
          spells: [
            {
              id: 'acid',
              name: 'Acid Arrow',
              level: 2,
              school: 'Evocation',
              castingTime: '1 action',
              range: '90 feet',
              duration: 'instantaneous',
              alwaysPrepared: true,
              description: 'A shimmering green arrow.',
            },
            {
              id: 'focus',
              name: 'Focus',
              level: 1,
              duration: 'Concentration, up to 1 minute',
              prepared: true,
            },
            { id: 'ritual', name: 'Ritual', level: 1, ritual: true },
          ],
        }
      : {}),
    notes: 'keep this note',
    hp: hpFixtures[query.get('hp') ?? 'string'],
  },
} as Character
Object.assign(window, { __characterFixture: fixtureCharacter })

function DashboardFixture() {
  const [campaigns, setCampaigns] = useState(campaignFixtures)
  useEffect(() => {
    const receive = (event: Event) =>
      setCampaigns((event as CustomEvent<CampaignWithRole[]>).detail)
    window.addEventListener('offline-campaign-data', receive)
    return () => window.removeEventListener('offline-campaign-data', receive)
  }, [])
  return (
    <AppShell title="DM Workspace" maxWidth="xl">
      <div className="mb-6 flex justify-end">
        <CreateCampaignButton />
      </div>
      <div className="grid grid-cols-1 gap-4 md:grid-cols-2 lg:grid-cols-3">
        {campaigns.map((campaign) => (
          <CampaignCard
            key={campaign.id}
            campaign={query.get('role') === 'player' ? { ...campaign, role: 'player' } : campaign}
          />
        ))}
      </div>
    </AppShell>
  )
}

const pendingSummon: SummonRequestWithRequester = {
  id: 'pending-1',
  campaign_id: mapScene.campaign_id,
  scene_id: mapScene.id,
  requester_id: 'luna',
  monster_name: 'Лесной дух',
  monster_entity_id: null,
  monster_count: 1,
  status: 'pending',
  resolved_by: null,
  resolved_at: null,
  created_at: '2026-11-05',
  requester: { id: 'luna', username: 'luna', display_name: 'Луна' },
}

function BattleMapFixture({ isDm, embedded = false }: { isDm: boolean; embedded?: boolean }) {
  const characters = query.has('myTurn')
    ? [{ ...fixtureCharacter, id: 'character-0', user_id: query.has('foreign') ? 'other' : 'self' }]
    : query.has('tokenPreparation')
      ? [
          {
            ...fixtureCharacter,
            name: 'Zero hero',
            data_json: { ...fixtureCharacter.data_json, hp: { current: 0, max: 8, temp: 0 } },
          },
        ]
      : []
  const monsters = query.has('tokenPreparation')
    ? ([
        { id: 'dice-monster', name: 'Dice goblin', data_json: { hp: '2d8+4' } },
        { id: 'broken-monster', name: 'Unknown creature', data_json: '{' },
      ] as unknown as Entity[])
    : []
  const [entries, setEntries] = useState(() =>
    (query.has('manyTokens') ? battleInitiative : mapInitiative).map((entry, index) => ({
      ...entry,
      is_current: query.has('current') && index === Number(query.get('turn') ?? 0),
      token: {
        ...entry.token,
        ...(query.has('withConditions')
          ? {
              conditions:
                index === 0
                  ? [
                      { name: 'poisoned' },
                      { name: 'grappled' },
                      { name: 'prone' },
                      { name: 'Благословение серебряной луны' },
                    ]
                  : index === 1
                    ? [{ name: 'blinded' }]
                    : index === 3
                      ? [{ name: 'Secret hidden omen' }]
                      : index === 5
                        ? [{ name: 'poisoned' }]
                        : [],
            }
          : {}),
        ...(query.has('hideEnemy') && index === 3 ? { is_hidden: true } : {}),
        ...(query.has('brokenPortrait') && index === 1 ? { image_url: '/broken-portrait' } : {}),
      },
    }))
  )
  useEffect(() => {
    Object.assign(window, { __turnEntries: entries })
    const update = (event: Event) => setEntries((event as CustomEvent<typeof entries>).detail)
    window.addEventListener('offline-turn-data', update)
    return () => window.removeEventListener('offline-turn-data', update)
  }, [entries])
  const [tokens, setTokens] = useState(query.has('manyTokens') ? battleTokens : mapTokens)
  useEffect(() => {
    const update = (event: Event) => setTokens((event as CustomEvent<typeof tokens>).detail)
    window.addEventListener('offline-token-data', update)
    return () => window.removeEventListener('offline-token-data', update)
  }, [])
  if (embedded)
    return (
      <div style={{ maxWidth: 700 }}>
        <SessionScenePanel
          campaignId="test"
          scenes={[mapScene]}
          activeScene={mapScene}
          tokens={tokens}
          characters={characters}
          monsters={monsters}
          initiative={entries}
          initialFog={[]}
          initialWalls={[]}
          initialTokenOwners={[]}
          initialSummonRequests={query.get('sceneTools') === 'initial' ? [pendingSummon] : []}
          campaignMembers={
            query.has('sceneTools')
              ? [{ user_id: 'luna', username: 'luna', display_name: 'Луна' }]
              : []
          }
          currentUserId="self"
        />
      </div>
    )
  return (
    <SceneView
      key={query.get('scene') ?? 'map'}
      scene={{
        ...mapScene,
        ...(query.has('mapImage') ? { image_url: 'private-map-revision' } : {}),
      }}
      tokens={tokens}
      characters={characters}
      monsters={monsters}
      initiative={query.has('combat') ? entries : []}
      initialFog={[]}
      initialWalls={[]}
      initialSummonRequests={[]}
      campaignId="test"
      isDm={isDm}
      currentUserId="self"
    />
  )
}

function Fixture() {
  const { lang } = useI18n()
  const [sessions, setSessions] = useState(sessionFixtures)
  const [sheetCharacter, setSheetCharacter] = useState(fixtureCharacter)
  useEffect(() => {
    const receive = (event: Event) => setSheetCharacter((event as CustomEvent<Character>).detail)
    window.addEventListener('offline-character-data', receive)
    return () => window.removeEventListener('offline-character-data', receive)
  }, [])
  useEffect(() => {
    const receiveServerProps = (event: Event) =>
      setSessions((event as CustomEvent<SessionWithRsvp[]>).detail)
    window.addEventListener('offline-session-data', receiveServerProps)
    return () => window.removeEventListener('offline-session-data', receiveServerProps)
  }, [])
  const [race, setRace] = useState('srd-2024_goliath')
  const [cls, setClass] = useState('srd-2024_fighter')
  const [subclass, setSubclass] = useState('')
  const isDm = query.get('role') !== 'player'
  const session = location.pathname.includes('session')
  const screen = query.get('screen')
  if (screen === 'login' || screen === 'signup' || screen === 'join')
    return (
      <main className="mx-auto w-full max-w-md p-4">
        {screen === 'login' ? (
          <LoginPage />
        ) : screen === 'signup' ? (
          <SignupPage />
        ) : (
          <JoinCampaignForm code="synthetic8" />
        )}
      </main>
    )
  if (screen === 'dashboard') return <DashboardFixture />
  if (screen === 'generators')
    return (
      <main className="mx-auto w-full max-w-5xl p-4">
        <LangToggle />
        <ThemeToggle />
        <GeneratorsClient />
      </main>
    )
  return (
    <DmScreenProvider>
      <CampaignShell>
        <CampaignHeader
          campaignId="test"
          name="Пепел и звёзды — приключения в забытых королевствах"
          genre="Фэнтези · Dungeons & Dragons"
          isDm={isDm}
          preferences={
            <>
              <LangToggle />
              <ThemeToggle />
            </>
          }
          search={
            <CommandPaletteWrapper campaignId="test" isDm={isDm} chapters={[]} entities={[]} />
          }
          actions={
            <>
              {isDm && (
                <>
                  {['Music', 'Handouts'].map((label) => (
                    <button
                      key={label}
                      aria-label={label}
                      className="h-11 w-11 rounded-xl border border-[var(--border-default)]"
                    >
                      ◇
                    </button>
                  ))}
                  <SessionModeToggle campaignId="test" />
                </>
              )}
              <button
                aria-label="Session log"
                className="h-11 w-11 rounded-xl border border-[var(--border-default)]"
              >
                ≡
              </button>
            </>
          }
          presence={<span className="px-2 text-xs">1 online</span>}
        />
        <div className="flex">
          <CampaignSidebar campaignId="test" isDm={isDm} />
          <main
            data-testid="workspace-main"
            className="min-w-0 flex-1 p-3 pb-24 sm:p-6 sm:pb-24 md:pb-6"
          >
            {screen === 'questObjectives' ? (
              <EntityDataForm
                entityId="quest"
                campaignId="test"
                type="quest"
                isDm={isDm}
                initialData={{
                  status: 'active',
                  reward: '50 gold',
                  notes: 'Existing notes',
                  ...(query.has('malformed')
                    ? { objectives: 'legacy data' }
                    : query.has('empty')
                      ? {}
                      : {
                          objectives: [
                            { id: 'one', text: 'Find the old tower', done: false },
                            { id: 'two', text: 'Talk to the keeper', done: true },
                          ],
                        }),
                }}
              />
            ) : screen === 'entities' ? (
              <EntitiesWorkspace
                campaignId="test"
                isDm={isDm}
                initialType={query.has('quest') || query.has('questJournal') ? 'quest' : 'all'}
                templates={[]}
                backlinksCounts={{ npc: 2 }}
                entities={
                  query.has('empty')
                    ? []
                    : query.has('questJournal')
                      ? questJournalFixtures
                      : [
                          {
                            id: 'npc',
                            type: 'npc',
                            name: 'Альма Alma',
                            description: 'Торговка у старой башни',
                            is_visible_to_players: true,
                            updated_at: '2026-11-11T10:00:00Z',
                          },
                          {
                            id: 'location',
                            type: 'location',
                            name: 'Башня Tower',
                            description: 'На берегу озера',
                            is_visible_to_players: true,
                            updated_at: '2026-11-12T10:00:00Z',
                          },
                          {
                            id: 'quest',
                            type: 'quest',
                            name: 'Зов Echo',
                            description: 'Найти пропавшего торговца',
                            is_visible_to_players: true,
                            updated_at: '2026-11-13T10:00:00Z',
                          },
                          {
                            id: 'note',
                            type: 'note',
                            name: 'Секрет Secret',
                            description: 'Дракон ждёт героев',
                            is_visible_to_players: false,
                            updated_at: '2026-11-13T11:00:00Z',
                          },
                        ]
                }
              />
            ) : screen === 'scene-library' ? (
              <ScenesClient
                campaignId="test"
                isDm={isDm}
                initialScenes={
                  query.has('empty')
                    ? []
                    : [
                        { ...mapScene, id: 'active', name: 'Observatory', is_active: true },
                        {
                          ...mapScene,
                          id: 'map',
                          name: 'Ancient ruins',
                          is_active: false,
                          image_url: 'private-map',
                        },
                        {
                          ...mapScene,
                          id: 'blank',
                          name: 'Tavern ' + 'Long name '.repeat(8),
                          is_active: false,
                        },
                      ]
                }
              />
            ) : screen === 'chapter-start' ? (
              isDm ? (
                <ChapterStartGuide campaignId="test" />
              ) : (
                <p>Player view</p>
              )
            ) : screen === 'initiative-sync' ? (
              <InitiativeSyncFixture />
            ) : screen === 'map-session' ? (
              <BattleMapFixture isDm={isDm} embedded />
            ) : screen === 'map' ? (
              <BattleMapFixture isDm={isDm} />
            ) : screen === 'sessions' ? (
              <SessionsClient
                initialNow={Date.parse('2026-11-07T12:00:00Z')}
                campaignId="test"
                initialSessions={query.has('sessionsEmpty') ? [] : sessions}
                initialRecaps={
                  query.has('recap')
                    ? {
                        'offline-past-session': {
                          session_id: 'offline-past-session',
                          events: 'The party reached the observatory.',
                          decisions: '',
                          next_steps: '',
                          published: query.get('recap') === 'published',
                          revision: 1,
                        },
                      }
                    : undefined
                }
                viewerId={query.get('viewer') ?? 'self'}
                isDm={isDm}
              />
            ) : screen === 'spells' ? (
              <SpellsClient
                campaignId="test"
                initialPage={query.has('initialError') ? { ok: false } : referencePage('spells')}
                characters={
                  query.has('spellEditor')
                    ? [
                        { id: 'offline-hero', name: 'Offline Hero' },
                        { id: 'offline-other', name: 'Another Hero with a long character name' },
                      ]
                    : []
                }
                canEdit={query.has('spellEditor')}
                lang={lang}
              />
            ) : screen === 'bestiary' ? (
              <BestiaryClient
                campaignId="test"
                initialPage={query.has('initialError') ? { ok: false } : referencePage('bestiary')}
                availableCRs={[
                  '0',
                  '1/8',
                  '1/4',
                  '1/2',
                  ...Array.from({ length: 30 }, (_, i) => String(i + 1)),
                ]}
                canEdit={query.has('monsterEditor')}
                lang={lang}
              />
            ) : screen === 'items' ? (
              <ItemsClient
                campaignId="test"
                initialPage={query.has('initialError') ? { ok: false } : catalogPage()}
                characters={
                  query.has('catalogEditor') ? [{ id: 'offline-hero', name: 'Offline Hero' }] : []
                }
                availableTypes={['Armor', 'Wand', 'Weapon', 'Wondrous Item', 'Uncatalogued Relic']}
                availableRarities={['common', 'rare', 'legendary']}
                canEditCampaign={false}
                lang={lang}
              />
            ) : screen === 'character-sheet' ? (
              <CharacterSheet
                character={sheetCharacter}
                campaignId="test"
                campaignName="Пепел и звёзды"
                owner={{ display_name: 'Мира', username: 'Mira' }}
                canEdit={query.get('readonly') !== 'true'}
                isDm={isDm}
              />
            ) : screen === 'character-create' ? (
              <CharacterWizard
                campaignId="test"
                species={
                  query.get('catalog') === 'fallback'
                    ? []
                    : [{ key: 'srd-2024_human', name: 'Human', name_ru: null, data: {} }]
                }
                classes={
                  query.get('catalog') === 'fallback'
                    ? []
                    : [
                        {
                          key: 'srd-2024_sorcerer',
                          name: 'Sorcerer',
                          name_ru: null,
                          data: { hit_die: 'D6' },
                        },
                        {
                          key: 'srd-2024_fighter',
                          name: 'Fighter',
                          name_ru: null,
                          data: { hit_die: 'D10' },
                        },
                      ]
                }
              />
            ) : screen === 'overview' ? (
              <CampaignOverview
                campaign={{
                  id: 'test',
                  name: 'Пепел и звёзды — приключения в забытых королевствах',
                  genre: 'Dungeons & Dragons',
                  description: query.has('long') ? 'Adventure'.repeat(30) : null,
                }}
                isDm={isDm}
                stats={
                  query.get('stats') === 'unavailable' ? null : overviewStats(query.get('stats'))
                }
                activeScene={{ id: 'active', name: 'The abandoned observatory' }}
                lang={lang}
                now={Date.parse('2026-10-29T08:00:00Z')}
              />
            ) : screen === 'editor' ? (
              <ChapterEditor
                campaignId="test"
                chapterId="chapter"
                chapterTitle="The observatory"
                initialContent="The observatory"
                readOnly={query.get('readonly') === 'true'}
              />
            ) : session ? (
              <SessionModeLayout campaignId="test" campaignName="Пепел и звёзды">
                <div className="flex min-h-0 flex-col" data-testid="chapter">
                  <SessionChapterPanel
                    campaignId="test"
                    chapters={[sessionChapter]}
                    activeChapter={sessionChapter}
                  />
                </div>
                <div className="flex min-h-0 flex-col overflow-auto" data-testid="scene">
                  <BattleMapFixture isDm={isDm} />
                </div>
                <SessionChatPanel
                  campaignId="test"
                  initialMessages={[]}
                  currentUserId="self"
                  isDm={isDm}
                />
              </SessionModeLayout>
            ) : (
              <div className="mx-auto max-w-3xl space-y-6">
                <div>
                  <p className="text-xs font-semibold tracking-widest text-[var(--accent-text)] uppercase">
                    Ваша группа
                  </p>
                  <h2 className="mt-2 text-3xl font-bold tracking-tight">
                    История начинается с героя
                  </h2>
                  <p className="mt-2 text-sm text-[var(--text-muted)]">
                    {characterSpeciesName(race, lang)} · {characterClassName(cls, lang)}
                  </p>
                </div>
                <section className="rounded-2xl border border-[var(--border-default)] bg-[var(--bg-surface)] p-5">
                  <WizardStep1
                    name="Элиан"
                    setName={() => {}}
                    raceSlug={race}
                    setRaceSlug={setRace}
                    classSlug={cls}
                    setClassSlug={setClass}
                    subclassSlug={subclass}
                    setSubclassSlug={setSubclass}
                    level={1}
                    setLevel={() => {}}
                    species={['human', 'elf', 'orc', 'goliath'].map((key) => ({
                      key: `srd-2024_${key}`,
                      name: key,
                      name_ru: null,
                      data: {},
                    }))}
                    classes={['fighter', 'wizard', 'paladin'].map((key) => ({
                      key: `srd-2024_${key}`,
                      name: key,
                      name_ru: '',
                      data: {},
                    }))}
                  />
                </section>
              </div>
            )}
          </main>
        </div>
        <MobileBottomNav campaignId="test" />
        <ChatPanel campaignId="test" initialMessages={[]} currentUserId="self" isDm={isDm} />
        {isDm && <DmScreen entities={[]} campaignId="test" />}
      </CampaignShell>
    </DmScreenProvider>
  )
}
createRoot(document.getElementById('root')!).render(
  <I18nProvider>
    <ThemeProvider initialTheme={query.get('theme') === 'light' ? 'light' : 'dark'}>
      <ToastProvider>
        <Fixture />
      </ToastProvider>
    </ThemeProvider>
  </I18nProvider>
)
