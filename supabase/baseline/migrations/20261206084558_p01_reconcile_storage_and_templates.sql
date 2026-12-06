-- Forward changes on the DEV checkpoint. Keep the whole upgrade atomic, including under CLI autocommit.
DO $p01_upgrade$
BEGIN
  LOCK TABLE public.entity_templates IN ACCESS EXCLUSIVE MODE;

  -- Stop on unclassified data. Retain the enum, keys, existing names and non-null payloads.
  IF EXISTS (
    SELECT 1 FROM public.entity_templates
    WHERE is_builtin <> (campaign_id IS NULL)
      OR char_length(description) > 5000
      OR jsonb_typeof(data_json) <> 'object'
  ) THEN
    RAISE EXCEPTION 'Template data needs review before reconciliation';
  END IF;

  -- Existing read paths already treat these two NULL values as these defaults.
  UPDATE public.entity_templates
  SET description = coalesce(description, ''), data_json = coalesce(data_json, '{}'::jsonb)
  WHERE description IS NULL OR data_json IS NULL;

  ALTER TABLE public.entity_templates
    ALTER COLUMN description SET NOT NULL,
    ALTER COLUMN data_json SET NOT NULL,
    ADD CONSTRAINT entity_templates_description_check CHECK (char_length(description) <= 5000),
    ADD CONSTRAINT entity_templates_payload_check CHECK (jsonb_typeof(data_json) = 'object'),
    ADD CONSTRAINT entity_templates_scope CHECK (is_builtin = (campaign_id IS NULL));

  CREATE INDEX entity_templates_campaign_type_name_idx
    ON public.entity_templates(campaign_id, type, name);

  DROP POLICY "Anyone can see builtin templates" ON public.entity_templates;
  DROP POLICY "DM creates templates" ON public.entity_templates;
  DROP POLICY "DM deletes own templates" ON public.entity_templates;
  DROP POLICY "DM sees campaign templates" ON public.entity_templates;
  DROP POLICY "DM updates own templates" ON public.entity_templates;

  REVOKE ALL ON public.entity_templates FROM PUBLIC, anon, authenticated;
  GRANT SELECT, INSERT, DELETE ON public.entity_templates TO authenticated;

  CREATE POLICY entity_templates_read ON public.entity_templates
    FOR SELECT TO authenticated
    USING (is_builtin OR public.is_campaign_dm(campaign_id));
  CREATE POLICY entity_templates_create ON public.entity_templates
    FOR INSERT TO authenticated
    WITH CHECK (NOT is_builtin AND campaign_id IS NOT NULL AND public.is_campaign_dm(campaign_id));
  CREATE POLICY entity_templates_delete ON public.entity_templates
    FOR DELETE TO authenticated
    USING (NOT is_builtin AND public.is_campaign_dm(campaign_id));

  -- Bucket configuration from DEV, separate from the schema-only archive.
  -- For an empty Storage catalog in a disposable restore.
  INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  VALUES
    ('avatars', 'avatars', true, 2097152, ARRAY['image/png', 'image/jpeg', 'image/webp']),
    ('handouts', 'handouts', false, 20971520, ARRAY['image/*']),
    ('music', 'music', false, 20971520, ARRAY['audio/mpeg', 'audio/ogg', 'audio/wav', 'audio/mp4']),
    ('scene-maps', 'scene-maps', false, NULL, NULL);

  -- Replays the token-art step from 20261114073437 after the checkpoint.
  -- Token art is private. Objects are immutable and scoped to an existing token.
  INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  VALUES ('token-art', 'token-art', false, 2097152, ARRAY['image/png', 'image/jpeg', 'image/webp']);

  CREATE POLICY "Read current visible token art" ON storage.objects
  FOR SELECT TO authenticated USING (
    bucket_id = 'token-art' AND EXISTS (
      SELECT 1 FROM public.tokens t
      JOIN public.campaign_members cm ON cm.campaign_id = t.campaign_id AND cm.user_id = (SELECT auth.uid())
      WHERE t.image_url = storage.objects.name
        AND split_part(storage.objects.name, '/', 1) = t.campaign_id::text
        AND split_part(storage.objects.name, '/', 2) = t.scene_id::text
        AND split_part(storage.objects.name, '/', 3) = t.id::text
        AND (NOT t.is_hidden OR cm.role = 'dm')
    )
  );

  CREATE POLICY "Upload own token art" ON storage.objects
  FOR INSERT TO authenticated WITH CHECK (
    bucket_id = 'token-art'
    AND storage.objects.name ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/[0-9a-f-]{36}/[0-9a-f-]{36}\.(png|jpg|webp)$'
    AND EXISTS (
      SELECT 1 FROM public.tokens t
      JOIN public.campaign_members cm ON cm.campaign_id = t.campaign_id AND cm.user_id = (SELECT auth.uid())
      WHERE split_part(storage.objects.name, '/', 1) = t.campaign_id::text
        AND split_part(storage.objects.name, '/', 2) = t.scene_id::text
        AND split_part(storage.objects.name, '/', 3) = t.id::text
        AND (cm.role = 'dm' OR t.owner_id = (SELECT auth.uid()))
    )
  );
END
$p01_upgrade$;
