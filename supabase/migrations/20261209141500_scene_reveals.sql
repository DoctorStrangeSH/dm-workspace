-- A scene reveal is one transaction over the existing protected handout and journal.
-- No master notes are read, serialized or broadcast.
create policy "Only DMs create scene reveal log entries"
on public.session_logs as restrictive for insert to authenticated
with check (
  event_type <> 'scene_reveal'
  or campaign_id in (select public.user_dm_campaign_ids())
);

-- Creating a private image is preparation, not a player-visible event.
create policy "Only DMs read unpublished handout creation events"
on public.session_logs as restrictive for select to authenticated
using (
  event_type <> 'handout_create'
  or campaign_id in (select public.user_dm_campaign_ids())
);

create function public.reveal_scene(
  p_campaign uuid,
  p_scene uuid,
  p_handout uuid,
  p_event uuid,
  p_clue text
) returns text
language plpgsql
security invoker
set search_path = pg_catalog
as $$
declare
  v_actor uuid := auth.uid();
  v_clue text := btrim(p_clue);
  v_metadata jsonb := jsonb_build_object('scene_id', p_scene, 'handout_id', p_handout);
  v_visible boolean;
  v_inserted uuid;
begin
  if v_actor is null or not exists (
    select 1 from public.user_dm_campaign_ids() as dm(campaign_id)
    where dm.campaign_id = p_campaign
  ) then
    return 'forbidden';
  end if;
  if p_event is null or v_clue is null or length(v_clue) not between 1 and 500 then
    return 'invalid';
  end if;
  if not exists (
    select 1 from public.scenes where id = p_scene and campaign_id = p_campaign
  ) then
    return 'unavailable';
  end if;

  -- Serialize this command per campaign before checking the replay and published image.
  perform pg_advisory_xact_lock(hashtextextended('dm-workspace:scene-reveal:' || p_campaign::text, 0));
  if exists (
    select 1 from public.session_logs
    where id = p_event and campaign_id = p_campaign and actor_id = v_actor
      and event_type = 'scene_reveal' and description = v_clue and metadata = v_metadata
  ) then
    return 'published';
  end if;

  select is_visible into v_visible
  from public.handouts
  where id = p_handout and campaign_id = p_campaign
  for update;
  if not found or v_visible then
    return 'unavailable';
  end if;

  insert into public.session_logs (id, campaign_id, actor_id, event_type, description, metadata)
  values (p_event, p_campaign, v_actor, 'scene_reveal', v_clue, v_metadata)
  on conflict (id) do nothing returning id into v_inserted;

  if v_inserted is null then
    return 'unavailable';
  end if;

  update public.handouts set is_visible = false
  where campaign_id = p_campaign and is_visible;
  update public.handouts set is_visible = true
  where id = p_handout and campaign_id = p_campaign;
  if not found then
    raise exception 'Scene reveal image could not be published';
  end if;
  return 'published';
end;
$$;

revoke all on function public.reveal_scene(uuid, uuid, uuid, uuid, text) from public, anon, service_role;
grant execute on function public.reveal_scene(uuid, uuid, uuid, uuid, text) to authenticated;
