-- Local experiment for the captured fixture. This file is not a migration.
BEGIN;

DO $guard$
BEGIN
  IF current_database() !~ '^hp_lab_[a-f0-9]{16}$'
     OR inet_server_addr() IS DISTINCT FROM '127.0.0.1'::inet
     OR current_setting('hp_lab.isolated', true) IS DISTINCT FROM current_database()
  THEN
    RAISE EXCEPTION 'Refusing non-isolated HP candidate target';
  END IF;
END
$guard$;

CREATE FUNCTION hp_lab.coordinated_linked_damage(target_id uuid, amount integer)
RETURNS integer
LANGUAGE plpgsql
SET search_path TO ''
AS $function$
DECLARE
  character_id_before uuid;
  campaign_id_before uuid;
  character_hp jsonb;
  token_ids uuid[];
  current_hp integer;
  max_hp integer;
  next_hp integer;
  changed integer;
BEGIN
  IF target_id IS NULL OR amount IS NULL OR amount < 0 OR amount > 1000000 THEN
    RAISE EXCEPTION 'Invalid damage request' USING ERRCODE = '22023';
  END IF;

  SELECT token.character_id, token.campaign_id
  INTO character_id_before, campaign_id_before
  FROM public.tokens AS token
  WHERE token.id = target_id;

  IF character_id_before IS NULL THEN
    RAISE EXCEPTION 'Expected a linked token' USING ERRCODE = 'P0002';
  END IF;

  SELECT character.data_json -> 'hp' INTO character_hp
  FROM public.characters AS character
  WHERE character.id = character_id_before AND character.campaign_id = campaign_id_before
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Linked character changed' USING ERRCODE = '40001';
  END IF;

  -- Take all sibling locks in the same order for either target token.
  token_ids := ARRAY(
    SELECT token.id
    FROM public.tokens AS token
    WHERE token.character_id = character_id_before
    ORDER BY token.id
    FOR UPDATE
  );

  IF NOT (target_id = ANY(token_ids)) THEN
    RAISE EXCEPTION 'Target link changed' USING ERRCODE = '40001';
  END IF;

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
  IF max_hp <= 0 OR current_hp > max_hp OR EXISTS (
    SELECT 1
    FROM public.tokens AS token
    LEFT JOIN public.scenes AS scene
      ON scene.id = token.scene_id AND scene.campaign_id = token.campaign_id
    WHERE token.id = ANY(token_ids)
      AND (
        token.campaign_id IS DISTINCT FROM campaign_id_before
        OR scene.id IS NULL
        OR token.hp_current IS DISTINCT FROM current_hp
        OR token.hp_max IS DISTINCT FROM max_hp
      )
  ) THEN
    RAISE EXCEPTION 'Linked HP or campaign disagree' USING ERRCODE = '40001';
  END IF;

  next_hp := greatest(0, current_hp - amount);
  UPDATE public.characters
  SET data_json = jsonb_set(data_json, '{hp,current}', to_jsonb(next_hp), false)
  WHERE id = character_id_before AND campaign_id = campaign_id_before;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Linked character update failed' USING ERRCODE = '40001';
  END IF;

  UPDATE public.tokens SET hp_current = next_hp WHERE id = ANY(token_ids);
  GET DIAGNOSTICS changed = ROW_COUNT;
  IF changed <> cardinality(token_ids) THEN
    RAISE EXCEPTION 'Linked token update incomplete' USING ERRCODE = '40001';
  END IF;

  RETURN next_hp;
END
$function$;

REVOKE ALL ON FUNCTION hp_lab.coordinated_linked_damage(uuid, integer) FROM PUBLIC;
COMMIT;
