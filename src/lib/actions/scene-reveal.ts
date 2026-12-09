'use server'

import { revalidatePath } from 'next/cache'
import { getCampaignAccess } from '@/lib/queries/access'
import { createClient } from '@/lib/supabase/server'

const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i

export async function listSceneRevealImages(campaignId: string) {
  if (!uuid.test(campaignId) || !(await getCampaignAccess(campaignId)).isDm) {
    return { error: 'forbidden' } as const
  }
  const supabase = await createClient()
  const { data, error } = await supabase
    .from('handouts')
    .select('id, name')
    .eq('campaign_id', campaignId)
    .eq('is_visible', false)
    .order('created_at', { ascending: false })
  if (error) return { error: 'load' } as const
  return { images: (data ?? []) as { id: string; name: string }[] }
}

export async function publishSceneReveal(
  campaignId: string,
  sceneId: string,
  handoutId: string,
  eventId: string,
  clue: string
) {
  const clean = typeof clue === 'string' ? clue.trim() : ''
  if (
    ![campaignId, sceneId, handoutId, eventId].every(
      (id) => typeof id === 'string' && uuid.test(id)
    ) ||
    !clean ||
    clean.length > 500
  ) {
    return { error: 'invalid' } as const
  }
  if (!(await getCampaignAccess(campaignId)).isDm) return { error: 'forbidden' } as const
  const supabase = await createClient()
  const { data, error } = await supabase.rpc('reveal_scene', {
    p_campaign: campaignId,
    p_scene: sceneId,
    p_handout: handoutId,
    p_event: eventId,
    p_clue: clean,
  })
  if (error) return { error: 'publish' } as const
  if (data === 'forbidden' || data === 'invalid' || data === 'unavailable') {
    return { error: data as 'forbidden' | 'invalid' | 'unavailable' }
  }
  if (data !== 'published') return { error: 'publish' } as const
  revalidatePath(`/campaign/${campaignId}`, 'layout')
  return { published: true } as const
}
