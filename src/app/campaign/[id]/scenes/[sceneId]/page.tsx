export const instant = false

import { connection } from 'next/server'
import { notFound, redirect } from 'next/navigation'
import { createClient } from '@/lib/supabase/server'
import { getCampaignAccess } from '@/lib/queries/access'
import { getCampaignMemberSummaries } from '@/lib/queries/campaigns'
import { getScene } from '@/lib/queries/scenes'
import { getSceneTokens } from '@/lib/queries/tokens'
import { getInitiative } from '@/lib/queries/initiative'
import { getFogAreas } from '@/lib/queries/fog'
import { getSceneWalls } from '@/lib/queries/walls'
import { getPendingSummonRequests } from '@/lib/queries/summon'
import { getTokenOwners } from '@/lib/queries/token-owners'
import { Breadcrumbs } from '@/components/breadcrumbs'
import SceneView from './scene-view'
import { getLang } from '@/lib/i18n/get-lang'
import { createT, getDictionary } from '@/lib/i18n/dictionaries'
import type { Character, Entity } from '@/lib/types'

export default async function ScenePage({
  params,
}: {
  params: Promise<{ id: string; sceneId: string }>
}) {
  await connection()

  const lang = await getLang()
  const t = createT(getDictionary(lang))

  const { id: campaignId, sceneId } = await params
  const { campaign, isDm, isMember } = await getCampaignAccess(campaignId)

  if (!campaign) notFound()
  if (!isMember) redirect('/dashboard')

  const scene = await getScene(sceneId)
  if (!scene || scene.campaign_id !== campaignId) notFound()

  const supabase = await createClient()
  const {
    data: { user },
  } = await supabase.auth.getUser()

  const [
    tokens,
    charactersRes,
    monstersRes,
    initiative,
    fog,
    walls,
    summonRequests,
    tokenOwners,
    campaignMembers,
  ] = await Promise.all([
    getSceneTokens(sceneId),
    supabase
      .from('characters')
      .select('*')
      .eq('campaign_id', campaignId)
      .eq('is_active', true)
      .order('name'),
    supabase
      .from('entities')
      .select('*')
      .eq('campaign_id', campaignId)
      .eq('type', 'monster')
      .order('name'),
    getInitiative(sceneId),
    getFogAreas(sceneId),
    getSceneWalls(sceneId),
    isDm ? getPendingSummonRequests(campaignId, sceneId) : Promise.resolve([]),
    getTokenOwners(sceneId),
    isDm ? getCampaignMemberSummaries(campaignId) : Promise.resolve([]),
  ])

  const characters = (charactersRes.data ?? []) as Character[]
  const monsters = (monstersRes.data ?? []) as Entity[]

  return (
    <div className="w-full min-w-0">
      <Breadcrumbs
        items={[
          { label: t('nav.dashboard'), href: '/dashboard' },
          { label: campaign.name, href: `/campaign/${campaignId}` },
          { label: t('nav.scenes'), href: `/campaign/${campaignId}/scenes` },
          { label: scene.name },
        ]}
        className="mb-4"
      />

      <SceneView
        scene={scene}
        tokens={tokens}
        characters={characters}
        monsters={monsters}
        initiative={initiative}
        initialFog={fog}
        initialWalls={walls}
        initialSummonRequests={summonRequests}
        initialTokenOwners={tokenOwners}
        campaignMembers={campaignMembers}
        campaignId={campaignId}
        isDm={isDm}
        currentUserId={user?.id ?? null}
      />
    </div>
  )
}
