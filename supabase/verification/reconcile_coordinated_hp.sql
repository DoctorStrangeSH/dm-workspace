-- Load into an administrator's transaction for an explicitly reviewed HP repair.
-- The session-local function creates no permanent database objects.
CREATE OR REPLACE FUNCTION pg_temp.p03_reconcile_linked_hp(
  p_character_id uuid,
  p_campaign_id uuid,
  p_expected_sheet_hp jsonb,
  p_expected_tokens jsonb,
  p_current integer,
  p_max integer
)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $function$
DECLARE
  sheet_data jsonb;
  sheet_hp jsonb;
  token_snapshot jsonb;
  repaired_hp jsonb;
  updated_tokens integer;
BEGIN
  IF p_current IS NULL OR p_max IS NULL OR p_max < 1 OR p_current NOT BETWEEN 0 AND p_max
     OR jsonb_typeof(p_expected_tokens) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Invalid confirmed HP or token snapshot' USING ERRCODE = '22023';
  END IF;

  SELECT character.data_json INTO sheet_data
  FROM public.characters AS character
  WHERE character.id = p_character_id AND character.campaign_id = p_campaign_id
  FOR UPDATE;
  IF NOT FOUND OR (sheet_data -> 'hp') IS DISTINCT FROM p_expected_sheet_hp THEN
    RAISE EXCEPTION 'Character HP snapshot changed' USING ERRCODE = '40001';
  END IF;
  IF jsonb_typeof(sheet_data) IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION 'Character sheet also needs review' USING ERRCODE = '22023';
  END IF;
  sheet_hp := sheet_data -> 'hp';

  PERFORM 1 FROM public.tokens
  WHERE character_id = p_character_id
  ORDER BY id FOR UPDATE;

  SELECT jsonb_agg(jsonb_build_object(
    'id', token.id, 'scene_id', token.scene_id,
    'hp_current', token.hp_current, 'hp_max', token.hp_max
  ) ORDER BY token.id) INTO token_snapshot
  FROM public.tokens AS token
  WHERE token.character_id = p_character_id;

  IF token_snapshot IS NULL OR token_snapshot IS DISTINCT FROM p_expected_tokens THEN
    RAISE EXCEPTION 'Linked token snapshot changed' USING ERRCODE = '40001';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.tokens AS token
    LEFT JOIN public.scenes AS scene ON scene.id = token.scene_id AND scene.campaign_id = p_campaign_id
    WHERE token.character_id = p_character_id
      AND (token.campaign_id IS DISTINCT FROM p_campaign_id OR scene.id IS NULL)
  ) THEN
    RAISE EXCEPTION 'Linked token is outside the character campaign' USING ERRCODE = '22023';
  END IF;

  IF sheet_hp -> 'temp' IS NOT NULL AND (
    jsonb_typeof(sheet_hp -> 'temp') IS DISTINCT FROM 'number'
    OR (sheet_hp ->> 'temp') !~ '^[0-9]{1,10}$'
  ) THEN
    RAISE EXCEPTION 'Temporary HP also needs review' USING ERRCODE = '22023';
  END IF;
  IF (sheet_hp ->> 'temp')::numeric > 2147483647 THEN
    RAISE EXCEPTION 'Temporary HP also needs review' USING ERRCODE = '22023';
  END IF;
  repaired_hp := CASE WHEN jsonb_typeof(sheet_hp) = 'object' THEN sheet_hp ELSE '{}'::jsonb END
    || jsonb_build_object('current', p_current, 'max', p_max);

  UPDATE public.characters SET data_json = jsonb_set(data_json, '{hp}', repaired_hp)
  WHERE id = p_character_id AND campaign_id = p_campaign_id;
  UPDATE public.tokens SET hp_current = p_current, hp_max = p_max
  WHERE character_id = p_character_id AND campaign_id = p_campaign_id;
  GET DIAGNOSTICS updated_tokens = ROW_COUNT;
  IF updated_tokens <> jsonb_array_length(p_expected_tokens) THEN
    RAISE EXCEPTION 'Linked token repair incomplete' USING ERRCODE = '40001';
  END IF;

  RETURN jsonb_build_object(
    'sheet_before', sheet_hp, 'tokens_before', token_snapshot,
    'sheet_after', repaired_hp, 'updated_tokens', updated_tokens
  );
END
$function$;
