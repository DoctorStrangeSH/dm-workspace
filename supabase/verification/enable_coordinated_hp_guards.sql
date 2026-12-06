BEGIN;
LOCK TABLE public.characters, public.tokens IN SHARE ROW EXCLUSIVE MODE;
DO $preflight$
BEGIN
  IF EXISTS (
    SELECT 1 FROM public.tokens AS token
    LEFT JOIN public.characters AS character
      ON character.id = token.character_id AND character.campaign_id = token.campaign_id
    LEFT JOIN public.scenes AS scene ON scene.id = token.scene_id AND scene.campaign_id = token.campaign_id
    WHERE token.character_id IS NOT NULL AND (
      character.id IS NULL OR scene.id IS NULL
      OR jsonb_typeof(character.data_json #> '{hp,current}') IS DISTINCT FROM 'number'
      OR jsonb_typeof(character.data_json #> '{hp,max}') IS DISTINCT FROM 'number'
      OR token.hp_current IS NULL OR token.hp_max IS NULL
      OR token.hp_current < 0 OR token.hp_max < 1 OR token.hp_current > token.hp_max
      OR token.hp_current::text IS DISTINCT FROM character.data_json #>> '{hp,current}'
      OR token.hp_max::text IS DISTINCT FROM character.data_json #>> '{hp,max}'
    )
  ) THEN
    RAISE EXCEPTION 'Resolve linked token HP discrepancies before enabling write guards';
  END IF;
END
$preflight$;
ALTER TABLE public.tokens ENABLE TRIGGER p03_token_write_guard;
ALTER TABLE public.characters ENABLE TRIGGER p03_character_write_guard;
REVOKE EXECUTE ON FUNCTION public.apply_token_hp_atomic(uuid, uuid, integer, text, integer)
FROM PUBLIC, anon, authenticated, service_role;
NOTIFY pgrst, 'reload schema';
COMMIT;
