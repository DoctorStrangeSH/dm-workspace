-- Run against the disposable PostgreSQL fixture from pr37_ci_fixture.sql.
begin;

create table public.sessions (
  id uuid primary key,
  campaign_id uuid not null,
  starts_at timestamptz not null,
  duration_minutes integer not null
);
grant select on public.sessions to authenticated;

create function public.is_campaign_dm(target_campaign_id uuid) returns boolean
language sql stable set search_path = public as $$
  select exists (
    select 1 from public.campaign_members
    where campaign_id = target_campaign_id and user_id = auth.uid() and role = 'dm'
  )
$$;
create function public.user_campaign_ids() returns setof uuid
language sql stable set search_path = public as $$
  select campaign_id from public.campaign_members where user_id = auth.uid()
$$;

\ir ../migrations/20261205091456_session_recaps.sql

insert into public.sessions values
 ('10000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', now() - interval '1 day', 180),
 ('10000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', now() - interval '1 minute', 180);

set local role authenticated;
select set_config('request.jwt.claim.sub','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true);
insert into public.session_recaps (session_id, events)
values ('10000000-0000-4000-8000-000000000001', 'The party left at dawn.');

do $$ begin
  if (select count(*) from public.session_recaps) <> 1 then
    raise exception 'GM could not read the draft';
  end if;
  begin
    insert into public.session_recaps (session_id, events)
    values ('10000000-0000-4000-8000-000000000002', 'Ongoing session');
    raise exception 'Ongoing session accepted a recap';
  exception when insufficient_privilege then null;
  end;
end $$;

select set_config('request.jwt.claim.sub','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',true);
do $$ begin
  if exists (select 1 from public.session_recaps) then raise exception 'Draft exposed to player'; end if;
  begin
    insert into public.session_recaps (session_id, events)
    values ('10000000-0000-4000-8000-000000000001', 'Player recap');
    raise exception 'Player could write a recap';
  exception when insufficient_privilege then null;
  end;
end $$;

select set_config('request.jwt.claim.sub','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true);
update public.session_recaps set published = true, revision = 2;
select set_config('request.jwt.claim.sub','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',true);
do $$ begin
  if not exists (select 1 from public.session_recaps where events = 'The party left at dawn.') then
    raise exception 'Published recap missing for player';
  end if;
  update public.session_recaps set events = 'Player edit';
  if found then raise exception 'Player edited the published recap'; end if;
end $$;

select set_config('request.jwt.claim.sub','cccccccc-cccc-4ccc-8ccc-cccccccccccc',true);
do $$ begin
  if exists (select 1 from public.session_recaps) then raise exception 'Foreign campaign recap exposed'; end if;
end $$;

select set_config('request.jwt.claim.sub','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true);
update public.session_recaps set published = false, revision = 3;
do $$ begin
  if not exists (select 1 from public.session_recaps where not published and events = 'The party left at dawn.') then
    raise exception 'Unpublishing lost the saved recap';
  end if;
end $$;

select set_config('request.jwt.claim.sub','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',true);
do $$ begin
  if exists (select 1 from public.session_recaps) then raise exception 'Unpublished recap exposed'; end if;
end $$;

reset role;
delete from public.sessions;
do $$ begin
  if exists (select 1 from public.session_recaps) then raise exception 'Orphan recap'; end if;
end $$;

rollback;
