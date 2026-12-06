-- Local experiment for the captured fixture. This file is not a migration.
BEGIN;

DO $guard$
BEGIN
  IF inet_server_addr() IS DISTINCT FROM '127.0.0.1'::inet OR NOT COALESCE(
    (current_database() ~ '^hp_lab_[a-f0-9]{16}$'
      AND current_setting('hp_lab.isolated', true) = current_database())
    OR (current_database() = 'postgres'
      AND current_setting('hp_lab.isolated', true) = 'disposable-supabase-stack'),
    false
  )
  THEN
    RAISE EXCEPTION 'Refusing non-isolated HP candidate target';
  END IF;
END
$guard$;

CREATE FUNCTION hp_lab.read_hp_pair(character_hp jsonb)
RETURNS TABLE (current_hp integer, max_hp integer)
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO ''
AS $function$
BEGIN
  IF jsonb_typeof(character_hp) IS DISTINCT FROM 'object'
     OR jsonb_typeof(character_hp -> 'current') IS DISTINCT FROM 'number'
     OR jsonb_typeof(character_hp -> 'max') IS DISTINCT FROM 'number'
     OR (character_hp ->> 'current') !~ '^[0-9]{1,10}$'
     OR (character_hp ->> 'max') !~ '^[0-9]{1,10}$'
  THEN
    RAISE EXCEPTION 'Invalid linked character HP' USING ERRCODE = '22023';
  END IF;

  IF (character_hp ->> 'current')::numeric > 2147483647
     OR (character_hp ->> 'max')::numeric > 2147483647
  THEN
    RAISE EXCEPTION 'Linked character HP outside integer range' USING ERRCODE = '22023';
  END IF;

  current_hp := (character_hp ->> 'current')::integer;
  max_hp := (character_hp ->> 'max')::integer;
  RETURN NEXT;
END
$function$;

CREATE FUNCTION hp_lab.lock_linked_hp(linked_character_id uuid, linked_campaign_id uuid)
RETURNS TABLE (current_hp integer, max_hp integer, token_ids uuid[])
LANGUAGE plpgsql
SET search_path TO ''
AS $function$
DECLARE
  character_hp jsonb;
BEGIN
  SELECT character.data_json -> 'hp' INTO character_hp
  FROM public.characters AS character
  WHERE character.id = linked_character_id AND character.campaign_id = linked_campaign_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Linked character changed' USING ERRCODE = '40001';
  END IF;

  -- Take all sibling locks in the same order for either target token.
  token_ids := ARRAY(
    SELECT token.id
    FROM public.tokens AS token
    WHERE token.character_id = linked_character_id
    ORDER BY token.id
    FOR UPDATE
  );

  SELECT hp.current_hp, hp.max_hp INTO STRICT current_hp, max_hp
  FROM hp_lab.read_hp_pair(character_hp) AS hp;

  IF max_hp <= 0 OR current_hp > max_hp OR EXISTS (
    SELECT 1
    FROM public.tokens AS token
    LEFT JOIN public.scenes AS scene
      ON scene.id = token.scene_id AND scene.campaign_id = token.campaign_id
    WHERE token.id = ANY(token_ids)
      AND (
        token.campaign_id IS DISTINCT FROM linked_campaign_id
        OR scene.id IS NULL
        OR token.hp_current IS DISTINCT FROM current_hp
        OR token.hp_max IS DISTINCT FROM max_hp
      )
  ) THEN
    RAISE EXCEPTION 'Linked HP or campaign disagree' USING ERRCODE = '40001';
  END IF;

  RETURN NEXT;
END
$function$;

CREATE FUNCTION hp_lab.apply_hp_value(
  current_hp integer, max_hp integer, amount integer, mode text, expected_hp integer
)
RETURNS integer
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO ''
AS $function$
BEGIN
  IF current_hp IS NULL OR max_hp IS NULL OR max_hp <= 0 OR current_hp < 0 OR current_hp > max_hp
     OR amount IS NULL OR amount < 0 OR amount > 1000000
     OR mode IS NULL OR mode NOT IN ('damage', 'heal', 'set')
     OR (mode = 'set' AND expected_hp IS NULL)
     OR (expected_hp IS NOT NULL AND expected_hp < 0) THEN
    RAISE EXCEPTION 'Invalid HP request' USING ERRCODE = '22023';
  END IF;

  IF expected_hp > max_hp THEN
    RAISE EXCEPTION 'Expected HP exceeds maximum' USING ERRCODE = '22023';
  END IF;
  IF expected_hp IS NOT NULL AND expected_hp <> current_hp THEN
    RAISE EXCEPTION 'HP changed; retry' USING ERRCODE = '40001';
  END IF;

  RETURN CASE mode
    WHEN 'damage' THEN greatest(0, current_hp - amount)
    WHEN 'heal' THEN least(max_hp, current_hp::bigint + amount)::integer
    WHEN 'set' THEN least(max_hp, amount)
  END;
END
$function$;

CREATE FUNCTION hp_lab.coordinated_linked_hp(
  target_id uuid, amount integer, mode text, expected_hp integer DEFAULT NULL
)
RETURNS integer
LANGUAGE plpgsql
SET search_path TO ''
AS $function$
DECLARE
  character_id_before uuid;
  campaign_id_before uuid;
  locked_hp record;
  next_hp integer;
  changed integer;
BEGIN
  IF target_id IS NULL THEN
    RAISE EXCEPTION 'Invalid token target' USING ERRCODE = '22023';
  END IF;

  SELECT token.character_id, token.campaign_id
  INTO character_id_before, campaign_id_before
  FROM public.tokens AS token
  WHERE token.id = target_id;

  IF character_id_before IS NULL THEN
    RAISE EXCEPTION 'Expected a linked token' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO STRICT locked_hp
  FROM hp_lab.lock_linked_hp(character_id_before, campaign_id_before);

  IF NOT (target_id = ANY(locked_hp.token_ids)) THEN
    RAISE EXCEPTION 'Target link changed' USING ERRCODE = '40001';
  END IF;

  next_hp := hp_lab.apply_hp_value(locked_hp.current_hp, locked_hp.max_hp, amount, mode, expected_hp);
  UPDATE public.characters
  SET data_json = jsonb_set(data_json, '{hp,current}', to_jsonb(next_hp), false)
  WHERE id = character_id_before AND campaign_id = campaign_id_before;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Linked character update failed' USING ERRCODE = '40001';
  END IF;

  UPDATE public.tokens SET hp_current = next_hp WHERE id = ANY(locked_hp.token_ids);
  GET DIAGNOSTICS changed = ROW_COUNT;
  IF changed <> cardinality(locked_hp.token_ids) THEN
    RAISE EXCEPTION 'Linked token update incomplete' USING ERRCODE = '40001';
  END IF;

  RETURN next_hp;
END
$function$;

CREATE FUNCTION hp_lab.coordinated_standalone_hp(
  target_id uuid, amount integer, mode text, expected_hp integer DEFAULT NULL
)
RETURNS integer
LANGUAGE plpgsql
SET search_path TO ''
AS $function$
DECLARE
  locked_token record;
  next_hp integer;
BEGIN
  SELECT token.character_id, token.hp_current, token.hp_max
  INTO locked_token
  FROM public.tokens AS token
  JOIN public.scenes AS scene ON scene.id = token.scene_id AND scene.campaign_id = token.campaign_id
  WHERE token.id = target_id
  FOR UPDATE OF token;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Token missing' USING ERRCODE = 'P0002';
  END IF;
  IF locked_token.character_id IS NOT NULL THEN
    RAISE EXCEPTION 'Token has a character link' USING ERRCODE = '40001';
  END IF;

  next_hp := hp_lab.apply_hp_value(locked_token.hp_current, locked_token.hp_max, amount, mode, expected_hp);
  UPDATE public.tokens SET hp_current = next_hp WHERE id = target_id AND character_id IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Standalone token update incomplete' USING ERRCODE = '40001';
  END IF;
  RETURN next_hp;
END
$function$;

CREATE FUNCTION hp_lab.coordinated_linked_token(new_token_id uuid, target_scene_id uuid, linked_character_id uuid)
RETURNS integer
LANGUAGE plpgsql
SET search_path TO ''
AS $function$
DECLARE
  target_campaign_id uuid;
  locked_hp record;
  inserted_hp integer;
BEGIN
  IF new_token_id IS NULL OR target_scene_id IS NULL OR linked_character_id IS NULL THEN
    RAISE EXCEPTION 'Invalid linked token request' USING ERRCODE = '22023';
  END IF;

  SELECT scene.campaign_id INTO target_campaign_id
  FROM public.scenes AS scene WHERE scene.id = target_scene_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Scene missing' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO STRICT locked_hp
  FROM hp_lab.lock_linked_hp(linked_character_id, target_campaign_id);

  INSERT INTO public.tokens(id, scene_id, campaign_id, character_id, name, hp_current, hp_max)
  SELECT new_token_id, scene.id, scene.campaign_id, linked_character_id,
         'coordinated local sibling', locked_hp.current_hp, locked_hp.max_hp
  FROM public.scenes AS scene
  WHERE scene.id = target_scene_id AND scene.campaign_id = target_campaign_id
  RETURNING hp_current INTO inserted_hp;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Scene changed during token creation' USING ERRCODE = '40001';
  END IF;

  RETURN inserted_hp;
END
$function$;

CREATE FUNCTION hp_lab.coordinated_relink_token(
  target_id uuid, expected_character_id uuid, new_character_id uuid
)
RETURNS integer
LANGUAGE plpgsql
SET search_path TO ''
AS $function$
DECLARE
  target_campaign_id uuid;
  old_hp record;
  new_hp record;
  locked_characters integer;
  relinked_hp integer;
BEGIN
  IF target_id IS NULL OR expected_character_id IS NULL OR new_character_id IS NULL
     OR expected_character_id = new_character_id THEN
    RAISE EXCEPTION 'Invalid relink request' USING ERRCODE = '22023';
  END IF;

  SELECT token.campaign_id INTO target_campaign_id
  FROM public.tokens AS token
  WHERE token.id = target_id AND token.character_id = expected_character_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Target link changed' USING ERRCODE = '40001';
  END IF;

  -- Both character locks precede any token lock, regardless of move direction.
  PERFORM 1
  FROM public.characters AS character
  WHERE character.id IN (expected_character_id, new_character_id)
    AND character.campaign_id = target_campaign_id
  ORDER BY character.id
  FOR UPDATE;
  GET DIAGNOSTICS locked_characters = ROW_COUNT;

  IF locked_characters <> 2 THEN
    RAISE EXCEPTION 'Expected both characters in the token campaign' USING ERRCODE = '40001';
  END IF;

  SELECT * INTO STRICT old_hp
  FROM hp_lab.lock_linked_hp(expected_character_id, target_campaign_id);
  IF NOT (target_id = ANY(old_hp.token_ids)) THEN
    RAISE EXCEPTION 'Target link changed' USING ERRCODE = '40001';
  END IF;

  SELECT * INTO STRICT new_hp
  FROM hp_lab.lock_linked_hp(new_character_id, target_campaign_id);

  UPDATE public.tokens
  SET character_id = new_character_id, hp_current = new_hp.current_hp, hp_max = new_hp.max_hp
  WHERE id = target_id
    AND campaign_id = target_campaign_id
    AND character_id = expected_character_id
  RETURNING hp_current INTO relinked_hp;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Relink update incomplete' USING ERRCODE = '40001';
  END IF;

  RETURN relinked_hp;
END
$function$;

CREATE FUNCTION hp_lab.coordinated_remove_token_link(
  target_id uuid, expected_character_id uuid, delete_token boolean
)
RETURNS integer
LANGUAGE plpgsql
SET search_path TO ''
AS $function$
DECLARE
  target_campaign_id uuid;
  locked_hp record;
  previous_hp integer;
BEGIN
  IF target_id IS NULL OR expected_character_id IS NULL OR delete_token IS NULL THEN
    RAISE EXCEPTION 'Invalid link removal request' USING ERRCODE = '22023';
  END IF;

  SELECT token.campaign_id INTO target_campaign_id
  FROM public.tokens AS token
  WHERE token.id = target_id AND token.character_id = expected_character_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Target link changed' USING ERRCODE = '40001';
  END IF;

  SELECT * INTO STRICT locked_hp
  FROM hp_lab.lock_linked_hp(expected_character_id, target_campaign_id);

  IF NOT (target_id = ANY(locked_hp.token_ids)) THEN
    RAISE EXCEPTION 'Target link changed' USING ERRCODE = '40001';
  END IF;

  IF delete_token THEN
    DELETE FROM public.tokens
    WHERE id = target_id AND character_id = expected_character_id
    RETURNING hp_current INTO previous_hp;
  ELSE
    UPDATE public.tokens
    SET character_id = NULL
    WHERE id = target_id AND character_id = expected_character_id
    RETURNING hp_current INTO previous_hp;
  END IF;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Link removal incomplete' USING ERRCODE = '40001';
  END IF;

  RETURN previous_hp;
END
$function$;

CREATE FUNCTION hp_lab.coordinated_character_save(
  target_character_id uuid, target_campaign_id uuid, expected_data jsonb, next_data jsonb
)
RETURNS void
LANGUAGE plpgsql
SET search_path TO ''
AS $function$
DECLARE
  locked_hp record;
  next_hp record;
  next_temp jsonb;
  changed integer;
BEGIN
  IF target_character_id IS NULL OR target_campaign_id IS NULL
     OR jsonb_typeof(expected_data) IS DISTINCT FROM 'object'
     OR jsonb_typeof(next_data) IS DISTINCT FROM 'object'
     OR length(next_data::text) > 200000 THEN
    RAISE EXCEPTION 'Invalid character save' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO STRICT locked_hp
  FROM hp_lab.lock_linked_hp(target_character_id, target_campaign_id);

  IF NOT EXISTS (
    SELECT 1 FROM public.characters
    WHERE id = target_character_id AND campaign_id = target_campaign_id
      AND data_json = expected_data
  ) THEN
    RAISE EXCEPTION 'Character changed; reload before saving' USING ERRCODE = '40001';
  END IF;

  SELECT * INTO STRICT next_hp FROM hp_lab.read_hp_pair(next_data -> 'hp');
  IF next_hp.max_hp <= 0 OR next_hp.current_hp > next_hp.max_hp THEN
    RAISE EXCEPTION 'Invalid character HP bounds' USING ERRCODE = '22023';
  END IF;

  next_temp := next_data #> '{hp,temp}';
  IF next_temp IS NOT NULL THEN
    IF jsonb_typeof(next_temp) IS DISTINCT FROM 'number' OR next_temp::text !~ '^[0-9]{1,10}$' THEN
      RAISE EXCEPTION 'Invalid temporary HP' USING ERRCODE = '22023';
    END IF;
    IF next_temp::numeric > 2147483647 THEN
      RAISE EXCEPTION 'Temporary HP outside integer range' USING ERRCODE = '22023';
    END IF;
  END IF;

  UPDATE public.characters SET data_json = next_data
  WHERE id = target_character_id AND campaign_id = target_campaign_id
    AND data_json = expected_data;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Character save incomplete' USING ERRCODE = '40001';
  END IF;

  IF next_hp.current_hp <> locked_hp.current_hp OR next_hp.max_hp <> locked_hp.max_hp THEN
    UPDATE public.tokens SET hp_current = next_hp.current_hp, hp_max = next_hp.max_hp
    WHERE id = ANY(locked_hp.token_ids);
    GET DIAGNOSTICS changed = ROW_COUNT;
    IF changed <> cardinality(locked_hp.token_ids) THEN
      RAISE EXCEPTION 'Linked token update incomplete' USING ERRCODE = '40001';
    END IF;
  END IF;
END
$function$;

REVOKE ALL ON FUNCTION hp_lab.apply_hp_value(integer, integer, integer, text, integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION hp_lab.coordinated_standalone_hp(uuid, integer, text, integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION hp_lab.read_hp_pair(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION hp_lab.coordinated_character_save(uuid, uuid, jsonb, jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION hp_lab.coordinated_remove_token_link(uuid, uuid, boolean) FROM PUBLIC;
REVOKE ALL ON FUNCTION hp_lab.coordinated_relink_token(uuid, uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION hp_lab.lock_linked_hp(uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION hp_lab.coordinated_linked_token(uuid, uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION hp_lab.coordinated_linked_hp(uuid, integer, text, integer) FROM PUBLIC;
COMMIT;
