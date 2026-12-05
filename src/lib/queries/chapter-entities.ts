import 'server-only'
import { createClient } from '@/lib/supabase/server'
import type { EntitySuggestion } from '@/lib/codemirror/wikilink-completion'

export async function getChapterEntitySuggestions(
  campaignId: string,
  isDm: boolean
): Promise<EntitySuggestion[]> {
  const supabase = await createClient()
  const query = supabase
    .from('entities')
    .select('id, name, type')
    .eq('campaign_id', campaignId)
    .order('name')
  if (!isDm) query.eq('is_visible_to_players', true)

  const { data } = await query
  return data ?? []
}
