create table public.session_recaps (
  session_id uuid primary key references public.sessions(id) on delete cascade,
  events text not null default '' check (char_length(events) <= 2000),
  decisions text not null default '' check (char_length(decisions) <= 2000),
  next_steps text not null default '' check (char_length(next_steps) <= 2000),
  published boolean not null default false,
  revision integer not null default 1 check (revision > 0),
  check (btrim(events) <> '' or btrim(decisions) <> '' or btrim(next_steps) <> '')
);

alter table public.session_recaps enable row level security;
revoke all on public.session_recaps from public, anon, authenticated;
grant select, insert on public.session_recaps to authenticated;
grant update (events, decisions, next_steps, published, revision)
  on public.session_recaps to authenticated;

create policy "Campaign can read published recaps and GM can read drafts"
on public.session_recaps for select to authenticated
using (
  exists (
    select 1 from public.sessions s
    where s.id = session_recaps.session_id
      and (
        public.is_campaign_dm(s.campaign_id)
        or (
          session_recaps.published
          and s.campaign_id in (select public.user_campaign_ids())
        )
      )
  )
);

create policy "GM can create a recap for a finished session"
on public.session_recaps for insert to authenticated
with check (
  exists (
    select 1 from public.sessions s
    where s.id = session_recaps.session_id
      and public.is_campaign_dm(s.campaign_id)
      and s.duration_minutes > 0
      and s.starts_at + s.duration_minutes * interval '1 minute' <= now()
  )
);

create policy "GM can edit a recap for a finished session"
on public.session_recaps for update to authenticated
using (
  exists (
    select 1 from public.sessions s
    where s.id = session_recaps.session_id
      and public.is_campaign_dm(s.campaign_id)
      and s.duration_minutes > 0
      and s.starts_at + s.duration_minutes * interval '1 minute' <= now()
  )
);
