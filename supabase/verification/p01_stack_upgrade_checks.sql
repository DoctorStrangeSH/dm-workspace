-- Assertions for the versioned upgrade, against the disposable full stack.
DO $$
BEGIN
  IF (
    SELECT count(*) FROM storage.buckets
    WHERE (id, name, public, file_size_limit, allowed_mime_types) IN (
      ('avatars', 'avatars', true, 2097152, ARRAY['image/png', 'image/jpeg', 'image/webp']),
      ('handouts', 'handouts', false, 20971520, ARRAY['image/*']),
      ('music', 'music', false, 20971520, ARRAY['audio/mpeg', 'audio/ogg', 'audio/wav', 'audio/mp4']),
      ('token-art', 'token-art', false, 2097152, ARRAY['image/png', 'image/jpeg', 'image/webp'])
    )
      OR (id = 'scene-maps' AND name = id AND NOT public
        AND file_size_limit IS NULL AND allowed_mime_types IS NULL)
  ) <> 5 THEN
    RAISE EXCEPTION 'Storage bucket configuration differs from the baseline upgrade';
  END IF;

  IF has_table_privilege('anon', 'public.entity_templates', 'SELECT')
     OR has_table_privilege('authenticated', 'public.entity_templates', 'UPDATE')
     OR NOT has_table_privilege('authenticated', 'public.entity_templates', 'SELECT')
     OR NOT has_table_privilege('authenticated', 'public.entity_templates', 'INSERT')
     OR NOT has_table_privilege('authenticated', 'public.entity_templates', 'DELETE')
     OR to_regclass('public.entity_templates_campaign_type_name_idx') IS NULL
  THEN
    RAISE EXCEPTION 'Entity template grants or index differ from the baseline upgrade';
  END IF;
  IF (SELECT count(*) FROM pg_policies
      WHERE schemaname = 'public' AND tablename = 'entity_templates'
        AND policyname IN ('entity_templates_read', 'entity_templates_create', 'entity_templates_delete')) <> 3
     OR (SELECT count(*) FROM pg_policies
         WHERE schemaname = 'storage' AND tablename = 'objects'
           AND policyname IN ('Read current visible token art', 'Upload own token art')) <> 2
  THEN
    RAISE EXCEPTION 'Missing policies from the baseline upgrade';
  END IF;
END $$;
