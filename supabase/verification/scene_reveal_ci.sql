-- Only for the disposable pr37_ci_fixture, after the Realtime migration.
begin;
create role service_role nologin;

create function public.user_dm_campaign_ids() returns setof uuid language sql stable as $$
  select campaign_id from public.campaign_members where user_id = auth.uid() and role = 'dm';
$$;

create table public.session_logs (
  id uuid primary key default gen_random_uuid(), campaign_id uuid not null,
  actor_id uuid, event_type text not null, description text not null, metadata jsonb
);
alter table public.session_logs enable row level security;
alter table public.handouts enable row level security;
grant select, insert on public.session_logs to authenticated;
grant update on public.handouts to authenticated;
create policy read_logs on public.session_logs for select to authenticated using (
  exists (select 1 from public.campaign_members m where m.user_id=auth.uid() and m.campaign_id=session_logs.campaign_id)
);
create policy insert_logs on public.session_logs for insert to authenticated with check (
  actor_id=auth.uid() and exists (select 1 from public.campaign_members m where m.user_id=auth.uid() and m.campaign_id=session_logs.campaign_id)
);
create policy read_handouts on public.handouts for select to authenticated using (
  exists (select 1 from public.campaign_members m where m.user_id=auth.uid() and m.campaign_id=handouts.campaign_id and (m.role='dm' or is_visible))
);
create policy update_handouts on public.handouts for update to authenticated using (
  campaign_id in (select public.user_dm_campaign_ids())
) with check (campaign_id in (select public.user_dm_campaign_ids()));
create trigger scene_reveal_fixture_handouts after update on public.handouts
for each row execute function public.broadcast_handout_changes();

\ir ../migrations/20261209141500_scene_reveals.sql

insert into public.session_logs (campaign_id, actor_id, event_type, description)
values ('11111111-1111-4111-8111-111111111111', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'handout_create', 'GM-ONLY SECRET TITLE');

-- Exercise an exception after inserting the journal row and changing the old image.
create function public.reject_fixture_reveal() returns trigger language plpgsql as $$
begin
  if new.is_visible and current_setting('fixture.reveal_fail', true) = 'on' then
    raise exception 'fixture forced publication failure' using errcode = 'P0420';
  end if;
  return new;
end $$;
create trigger reject_fixture_reveal before update on public.handouts
for each row execute function public.reject_fixture_reveal();

set local role authenticated;
select set_config('request.jwt.claim.sub','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',true);
do $$
begin
  if exists (select 1 from public.session_logs where event_type = 'handout_create') then
    raise exception 'Unpublished material name leaked through the journal';
  end if;
  if exists (select 1 from public.handouts where id='66666666-6666-4666-8666-666666666666') then
    raise exception 'Player can see the prepared illustration';
  end if;
  if public.reveal_scene('11111111-1111-4111-8111-111111111111','33333333-3333-4333-8333-333333333333',
     '66666666-6666-4666-8666-666666666666','00000000-0000-4000-8000-000000000001','Denied') <> 'forbidden' then
    raise exception 'Player published a scene';
  end if;
  begin
    insert into public.session_logs(campaign_id,actor_id,event_type,description)
    values ('11111111-1111-4111-8111-111111111111',auth.uid(),'scene_reveal','Not a DM entry');
    raise exception 'Player could write a GM event';
  exception when insufficient_privilege then null;
  end;
end;
$$;

select set_config('request.jwt.claim.sub','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true);
do $$
declare
  c constant uuid := '11111111-1111-4111-8111-111111111111';
  s constant uuid := '33333333-3333-4333-8333-333333333333';
  h constant uuid := '66666666-6666-4666-8666-666666666666';
  e constant uuid := '00000000-0000-4000-8000-000000000002';
begin
  if not exists (select 1 from public.session_logs where event_type = 'handout_create') then
    raise exception 'GM no longer sees their preparation log';
  end if;
  if public.reveal_scene(c,s,'77777777-7777-4777-8777-777777777777',e,'Wrong image') <> 'unavailable'
     or public.reveal_scene(c,'44444444-4444-4444-8444-444444444444',h,e,'Wrong scene') <> 'unavailable'
     or public.reveal_scene(c,s,h,e,repeat('x',501)) <> 'invalid' then
    raise exception 'Invalid or cross-campaign input accepted';
  end if;
  if (select count(*) from public.handouts where campaign_id=c and is_visible) <> 1
     or exists (select 1 from public.session_logs where event_type='scene_reveal') then
    raise exception 'Invalid reveal changed the previous scene';
  end if;
  perform set_config('fixture.reveal_fail', 'on', true);
  begin
    perform public.reveal_scene(c,s,h,e,'The letter is on the table.');
    raise exception 'Expected the test failure during publication';
  exception when sqlstate 'P0420' then null;
  end;
  perform set_config('fixture.reveal_fail', 'off', true);
  if exists (select 1 from public.session_logs where event_type='scene_reveal')
     or not exists (select 1 from public.handouts where id='55555555-5555-4555-8555-555555555555' and is_visible)
     or exists (select 1 from public.handouts where id=h and is_visible) then
    raise exception 'Failure left published data or hid the previous illustration';
  end if;
  if public.reveal_scene(c,s,h,e,' The letter is on the table. ') <> 'published'
     or public.reveal_scene(c,s,h,e,'The letter is on the table.') <> 'published'
     or public.reveal_scene(c,s,h,e,'Different payload') <> 'unavailable' then
    raise exception 'Publication or safe replay failed';
  end if;
  if (select count(*) from public.session_logs where event_type='scene_reveal') <> 1
     or (select count(*) from public.handouts where campaign_id=c and is_visible) <> 1
     or not exists (select 1 from public.handouts where id=h and is_visible) then
    raise exception 'Expected one journal entry and one new visible illustration';
  end if;
end;
$$;

select set_config('request.jwt.claim.sub','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',true);
do $$ begin
  if not exists (select 1 from public.session_logs where event_type='scene_reveal' and description='The letter is on the table.')
     or not exists (select 1 from public.handouts where id='66666666-6666-4666-8666-666666666666') then
    raise exception 'Player did not receive the published clue and image';
  end if;
  if exists (select 1 from public.handouts where id='55555555-5555-4555-8555-555555555555') then
    raise exception 'Previous image still visible to player';
  end if;
end $$;

select set_config('request.jwt.claim.sub','cccccccc-cccc-4ccc-8ccc-cccccccccccc',true);
do $$ begin
  if exists (select 1 from public.session_logs where event_type='scene_reveal')
     or exists (select 1 from public.handouts where id='66666666-6666-4666-8666-666666666666') then
    raise exception 'Published clue or image crossed campaigns';
  end if;
end $$;

reset role;
do $$ begin
  if (select count(*) from realtime.sent where event = 'INSERT' and payload->'record'->>'id'='66666666-6666-4666-8666-666666666666') <> 1 then
    raise exception 'Expected one visible illustration broadcast';
  end if;
  if exists (
    select 1 from realtime.sent where payload::text like '%GM-ONLY%'
      or payload::text like '%letter is on the table%'
      or payload::text like '%image_url%'
  ) then raise exception 'Unexpected data on the handout broadcast'; end if;
  if has_function_privilege('anon','public.reveal_scene(uuid,uuid,uuid,uuid,text)','execute') then
    raise exception 'Anonymous execution granted';
  end if;
end $$;
rollback;
