-- Coordinated HP write API. Install before switching application writers.
-- Apply and grant all functions together in one transaction.
DO $migration$
BEGIN
  CREATE SCHEMA dm_hp;

  REVOKE ALL ON SCHEMA dm_hp FROM PUBLIC, anon, authenticated, service_role;

  CREATE FUNCTION dm_hp.read_hp_pair(character_hp jsonb)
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

  CREATE FUNCTION dm_hp.lock_linked_hp(linked_character_id uuid, linked_campaign_id uuid)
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
    FROM dm_hp.read_hp_pair(character_hp) AS hp;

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

  CREATE FUNCTION dm_hp.apply_hp_value(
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

  CREATE FUNCTION dm_hp.coordinated_linked_hp(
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
    FROM dm_hp.lock_linked_hp(character_id_before, campaign_id_before);

    IF NOT (target_id = ANY(locked_hp.token_ids)) THEN
      RAISE EXCEPTION 'Target link changed' USING ERRCODE = '40001';
    END IF;

    next_hp := dm_hp.apply_hp_value(locked_hp.current_hp, locked_hp.max_hp, amount, mode, expected_hp);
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

  CREATE FUNCTION dm_hp.coordinated_standalone_hp(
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

    next_hp := dm_hp.apply_hp_value(locked_token.hp_current, locked_token.hp_max, amount, mode, expected_hp);
    UPDATE public.tokens SET hp_current = next_hp WHERE id = target_id AND character_id IS NULL;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Standalone token update incomplete' USING ERRCODE = '40001';
    END IF;
    RETURN next_hp;
  END
  $function$;

  CREATE FUNCTION dm_hp.coordinated_character_save(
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
    old_hp_valid boolean;
    changed integer;
  BEGIN
    IF target_character_id IS NULL OR target_campaign_id IS NULL
       OR jsonb_typeof(expected_data) IS DISTINCT FROM 'object'
       OR jsonb_typeof(next_data) IS DISTINCT FROM 'object'
       OR length(next_data::text) > 200000 THEN
      RAISE EXCEPTION 'Invalid character save' USING ERRCODE = '22023';
    END IF;

    PERFORM 1 FROM public.characters
    WHERE id = target_character_id AND campaign_id = target_campaign_id
      AND data_json = expected_data FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Character changed; reload before saving' USING ERRCODE = '40001';
    END IF;

    BEGIN
      SELECT current_hp <= max_hp AND max_hp > 0 INTO STRICT old_hp_valid
      FROM dm_hp.read_hp_pair(expected_data -> 'hp');
    EXCEPTION WHEN invalid_parameter_value THEN
      old_hp_valid := false;
    END;
    IF old_hp_valid THEN
      SELECT * INTO STRICT locked_hp FROM dm_hp.lock_linked_hp(target_character_id, target_campaign_id);
    ELSE
      SELECT NULL::integer AS current_hp, NULL::integer AS max_hp, ARRAY(
        SELECT id FROM public.tokens WHERE character_id = target_character_id ORDER BY id FOR UPDATE
      ) AS token_ids INTO locked_hp;
      IF EXISTS (
        SELECT 1 FROM public.tokens AS token
        LEFT JOIN public.scenes AS scene ON scene.id = token.scene_id AND scene.campaign_id = target_campaign_id
        WHERE token.id = ANY(locked_hp.token_ids) AND (
          token.hp_current IS NOT NULL OR token.hp_max IS NOT NULL
          OR token.campaign_id IS DISTINCT FROM target_campaign_id OR scene.id IS NULL
        )
      ) THEN
        RAISE EXCEPTION 'Recorded token HP needs reconciliation' USING ERRCODE = '40001';
      END IF;
    END IF;

    SELECT * INTO STRICT next_hp FROM dm_hp.read_hp_pair(next_data -> 'hp');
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

    IF ROW(next_hp.current_hp, next_hp.max_hp) IS DISTINCT FROM ROW(locked_hp.current_hp, locked_hp.max_hp)
       AND cardinality(locked_hp.token_ids) > 0 THEN
      UPDATE public.tokens SET hp_current = next_hp.current_hp, hp_max = next_hp.max_hp
      WHERE id = ANY(locked_hp.token_ids);
      GET DIAGNOSTICS changed = ROW_COUNT;
      IF changed <> cardinality(locked_hp.token_ids) THEN
        RAISE EXCEPTION 'Linked token update incomplete' USING ERRCODE = '40001';
      END IF;
    END IF;
  END
  $function$;

  CREATE FUNCTION dm_hp.may_change_token_hp(actor_id uuid, target_id uuid, target_campaign uuid)
  RETURNS boolean
  LANGUAGE sql STABLE
  SET search_path = ''
  AS $function$
    SELECT EXISTS (
      SELECT 1 FROM public.campaigns AS campaign
      JOIN public.tokens AS token ON token.campaign_id = campaign.id
      WHERE campaign.id = target_campaign AND token.id = target_id
        AND (campaign.owner_id = actor_id OR (
          EXISTS (
            SELECT 1 FROM public.campaign_members AS member
            WHERE member.campaign_id = campaign.id AND member.user_id = actor_id
          ) AND (token.owner_id = actor_id OR EXISTS (
            SELECT 1 FROM public.token_owners AS owner
            WHERE owner.token_id = token.id AND owner.campaign_id = campaign.id
              AND owner.user_id = actor_id
          ))
        ))
    );
  $function$;

  REVOKE ALL ON FUNCTION dm_hp.read_hp_pair(jsonb) FROM PUBLIC, anon, authenticated, service_role;

  REVOKE ALL ON FUNCTION dm_hp.lock_linked_hp(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;

  REVOKE ALL ON FUNCTION dm_hp.apply_hp_value(integer, integer, integer, text, integer) FROM PUBLIC, anon, authenticated, service_role;

  REVOKE ALL ON FUNCTION dm_hp.coordinated_linked_hp(uuid, integer, text, integer) FROM PUBLIC, anon, authenticated, service_role;

  REVOKE ALL ON FUNCTION dm_hp.coordinated_standalone_hp(uuid, integer, text, integer) FROM PUBLIC, anon, authenticated, service_role;

  REVOKE ALL ON FUNCTION dm_hp.coordinated_character_save(uuid, uuid, jsonb, jsonb) FROM PUBLIC, anon, authenticated, service_role;

  REVOKE ALL ON FUNCTION dm_hp.may_change_token_hp(uuid, uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;

  CREATE FUNCTION public.p03_apply_token_hp(
    p_token_id uuid, p_scene_id uuid, p_amount integer, p_mode text, p_expected_hp integer DEFAULT NULL
  )
  RETURNS integer
  LANGUAGE plpgsql SECURITY DEFINER
  SET search_path = ''
  AS $function$
  DECLARE
    actor_id uuid := auth.uid();
    target_campaign uuid;
    linked_character uuid;
    locked_link uuid;
  BEGIN
    IF actor_id IS NULL THEN
      RAISE EXCEPTION 'Token HP access denied' USING ERRCODE = '42501';
    END IF;

    SELECT token.campaign_id, token.character_id INTO target_campaign, linked_character
    FROM public.tokens AS token
    JOIN public.scenes AS scene ON scene.id = token.scene_id AND scene.campaign_id = token.campaign_id
    WHERE token.id = p_token_id AND token.scene_id = p_scene_id;
    IF NOT FOUND OR NOT dm_hp.may_change_token_hp(actor_id, p_token_id, target_campaign) THEN
      RAISE EXCEPTION 'Token HP access denied' USING ERRCODE = '42501';
    END IF;

    -- Hold current campaign and membership authority through the write.
    PERFORM 1 FROM public.campaigns WHERE id = target_campaign FOR SHARE;
    PERFORM 1 FROM public.scenes
    WHERE id = p_scene_id AND campaign_id = target_campaign FOR SHARE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Token scene changed' USING ERRCODE = '40001';
    END IF;
    PERFORM 1 FROM public.campaign_members
    WHERE campaign_id = target_campaign AND user_id = actor_id FOR SHARE;

    IF linked_character IS NOT NULL THEN
      PERFORM dm_hp.lock_linked_hp(linked_character, target_campaign);
    END IF;
    SELECT token.character_id INTO locked_link FROM public.tokens AS token
    WHERE token.id = p_token_id AND token.scene_id = p_scene_id AND token.campaign_id = target_campaign
    FOR UPDATE;
    IF NOT FOUND OR locked_link IS DISTINCT FROM linked_character THEN
      RAISE EXCEPTION 'Token link or scene changed' USING ERRCODE = '40001';
    END IF;

    PERFORM 1 FROM public.token_owners
    WHERE token_id = p_token_id AND campaign_id = target_campaign AND user_id = actor_id FOR SHARE;
    IF NOT dm_hp.may_change_token_hp(actor_id, p_token_id, target_campaign) THEN
      RAISE EXCEPTION 'Token HP access denied' USING ERRCODE = '42501';
    END IF;

    IF linked_character IS NULL THEN
      RETURN dm_hp.coordinated_standalone_hp(p_token_id, p_amount, p_mode, p_expected_hp);
    END IF;
    RETURN dm_hp.coordinated_linked_hp(p_token_id, p_amount, p_mode, p_expected_hp);
  END
  $function$;

  CREATE FUNCTION public.p03_save_character_hp(
    p_character_id uuid, p_campaign_id uuid, p_expected jsonb, p_next jsonb
  )
  RETURNS boolean
  LANGUAGE plpgsql SECURITY DEFINER
  SET search_path = ''
  AS $function$
  DECLARE
    actor_id uuid := auth.uid();
    campaign_owner uuid;
    is_member boolean;
  BEGIN
    IF actor_id IS NULL THEN
      RAISE EXCEPTION 'Character HP access denied' USING ERRCODE = '42501';
    END IF;

    SELECT owner_id INTO campaign_owner FROM public.campaigns
    WHERE id = p_campaign_id FOR SHARE;
    PERFORM 1 FROM public.campaign_members
    WHERE campaign_id = p_campaign_id AND user_id = actor_id FOR SHARE;
    is_member := FOUND;

    -- Resolve authority before locking this character, then hold the authorized row.
    PERFORM 1 FROM public.characters AS character
    WHERE character.id = p_character_id AND character.campaign_id = p_campaign_id
      AND (campaign_owner = actor_id OR (is_member AND character.user_id = actor_id))
    FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Character HP access denied' USING ERRCODE = '42501';
    END IF;

    PERFORM dm_hp.coordinated_character_save(p_character_id, p_campaign_id, p_expected, p_next);
    RETURN true;
  END
  $function$;

  REVOKE ALL ON FUNCTION public.p03_apply_token_hp(uuid, uuid, integer, text, integer) FROM PUBLIC, anon, authenticated, service_role;

  GRANT EXECUTE ON FUNCTION public.p03_apply_token_hp(uuid, uuid, integer, text, integer) TO authenticated;

  REVOKE ALL ON FUNCTION public.p03_save_character_hp(uuid, uuid, jsonb, jsonb) FROM PUBLIC, anon, authenticated, service_role;

  GRANT EXECUTE ON FUNCTION public.p03_save_character_hp(uuid, uuid, jsonb, jsonb) TO authenticated;

  NOTIFY pgrst, 'reload schema';
END
$migration$;
