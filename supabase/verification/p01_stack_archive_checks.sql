-- Only called by the disposable local stack runner after archive replay.
BEGIN;
DO $$
BEGIN
  IF (SELECT count(*) FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public'
        AND tablename IN ('chapters', 'entities', 'initiative', 'messages', 'tokens')) <> 5 THEN
    RAISE EXCEPTION 'Missing expected Realtime publication tables';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects')
     OR NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'realtime' AND tablename = 'messages') THEN
    RAISE EXCEPTION 'Missing archive policies on a managed Supabase relation';
  END IF;
END $$;

INSERT INTO auth.users (id, email, raw_user_meta_data)
SELECT id::uuid, label || '@example.invalid', jsonb_build_object('username', label, 'display_name', label)
FROM (VALUES
  ('00000000-0000-4000-8000-000000000001', 'fixture-dm'),
  ('00000000-0000-4000-8000-000000000002', 'fixture-player'),
  ('00000000-0000-4000-8000-000000000003', 'fixture-outsider')
) AS test_users(id, label);

WITH campaign AS (
  INSERT INTO public.campaigns (name, owner_id)
  VALUES ('P-01 disposable fixture', '00000000-0000-4000-8000-000000000001')
  RETURNING id
), member AS (
  INSERT INTO public.campaign_members (campaign_id, user_id, role)
  SELECT id, '00000000-0000-4000-8000-000000000002', 'player' FROM campaign
), sessions AS (
  INSERT INTO public.sessions (campaign_id, title, starts_at, created_by)
  SELECT campaign.id, fixture.title, now(), '00000000-0000-4000-8000-000000000001'
  FROM campaign CROSS JOIN (VALUES ('Published'), ('Draft')) AS fixture(title)
  RETURNING id, title
)
INSERT INTO public.session_recaps (session_id, events, published)
SELECT id, 'P-01 disposable fixture', title = 'Published' FROM sessions;

SET LOCAL ROLE authenticated;
DO $$
DECLARE
  test_user record;
  visible integer;
BEGIN
  FOR test_user IN SELECT * FROM (VALUES
    ('00000000-0000-4000-8000-000000000001', 2),
    ('00000000-0000-4000-8000-000000000002', 1),
    ('00000000-0000-4000-8000-000000000003', 0)
  ) AS actors(id, expected) LOOP
    PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', test_user.id, 'role', 'authenticated')::text, true);
    SELECT count(*) INTO visible FROM public.session_recaps;
    IF visible <> test_user.expected THEN
      RAISE EXCEPTION 'Expected % visible recaps, found %', test_user.expected, visible;
    END IF;
  END LOOP;
END $$;
ROLLBACK;
