-- Install the token lifecycle API and dormant write guards as one transaction.
DO $migration$
BEGIN
  CREATE FUNCTION dm_hp.scene_actor(target_scene uuid)
  RETURNS TABLE (campaign_id uuid, actor_id uuid, is_dm boolean)
  LANGUAGE plpgsql
  SET search_path = ''
  AS $function$
  BEGIN
    actor_id := auth.uid();
    IF actor_id IS NULL THEN
      RAISE EXCEPTION 'Scene access denied' USING ERRCODE = '42501';
    END IF;
    SELECT campaign.id, campaign.owner_id = actor_id INTO campaign_id, is_dm
    FROM public.scenes AS scene JOIN public.campaigns AS campaign ON campaign.id = scene.campaign_id
    WHERE scene.id = target_scene FOR SHARE OF campaign, scene;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Scene access denied' USING ERRCODE = '42501';
    END IF;
    IF NOT is_dm THEN
      PERFORM 1 FROM public.campaign_members AS member
      WHERE member.campaign_id = scene_actor.campaign_id AND member.user_id = actor_id FOR SHARE;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'Scene access denied' USING ERRCODE = '42501';
      END IF;
    END IF;
    RETURN NEXT;
  END
  $function$;

  CREATE FUNCTION public.p03_create_token(p_scene_id uuid, p_token jsonb)
  RETURNS uuid
  LANGUAGE plpgsql SECURITY DEFINER
  SET search_path = ''
  AS $function$
  DECLARE
    actor record;
    requested record;

    owner_id_value uuid;
    current_hp_value integer;
    max_hp_value integer;
    created_id uuid;
  BEGIN
    SELECT * INTO STRICT actor FROM dm_hp.scene_actor(p_scene_id);
    IF jsonb_typeof(p_token) IS DISTINCT FROM 'object' OR length(p_token::text) > 4000 THEN
      RAISE EXCEPTION 'Invalid token data' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO requested FROM jsonb_to_record(p_token) AS properties(
      name text, character_id uuid, entity_id uuid, owner_id uuid, x integer, y integer,
      size integer, hp_current integer, hp_max integer, image_url text, color text
    );
    IF coalesce(length(btrim(requested.name)), 0) NOT BETWEEN 1 AND 150
       OR requested.x IS NULL OR requested.y IS NULL
       OR coalesce(requested.size, 1) NOT BETWEEN 1 AND 10
       OR (requested.image_url IS NOT NULL AND (
         length(requested.image_url) > 2048 OR requested.image_url !~* '^https?://[^[:space:]]+$'
       ))
       OR (requested.color IS NOT NULL AND requested.color !~ '^#[0-9a-fA-F]{6}$')
    THEN
      RAISE EXCEPTION 'Invalid token data' USING ERRCODE = '22023';
    END IF;
    IF NOT actor.is_dm AND (requested.character_id IS NULL OR requested.entity_id IS NOT NULL) THEN
      RAISE EXCEPTION 'Token creation denied' USING ERRCODE = '42501';
    END IF;
    IF requested.entity_id IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM public.entities WHERE id = requested.entity_id AND campaign_id = actor.campaign_id
    ) THEN
      RAISE EXCEPTION 'Token entity is outside the campaign' USING ERRCODE = '42501';
    END IF;
    owner_id_value := CASE WHEN actor.is_dm THEN requested.owner_id ELSE actor.actor_id END;
    IF owner_id_value IS NOT NULL AND owner_id_value <> actor.actor_id AND NOT EXISTS (
      SELECT 1 FROM public.campaign_members WHERE campaign_id = actor.campaign_id AND user_id = owner_id_value
    ) THEN
      RAISE EXCEPTION 'Token owner is outside the campaign' USING ERRCODE = '42501';
    END IF;

    IF requested.character_id IS NOT NULL THEN
      PERFORM 1 FROM public.characters AS character
      WHERE character.id = requested.character_id AND character.campaign_id = actor.campaign_id
        AND (actor.is_dm OR character.user_id = actor.actor_id)
      FOR UPDATE;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'Character link denied' USING ERRCODE = '42501';
      END IF;
      SELECT hp.current_hp, hp.max_hp INTO STRICT current_hp_value, max_hp_value
      FROM dm_hp.lock_linked_hp(requested.character_id, actor.campaign_id) AS hp;
    ELSE
      current_hp_value := requested.hp_current;
      max_hp_value := requested.hp_max;
      IF (current_hp_value IS NULL) <> (max_hp_value IS NULL)
         OR current_hp_value < 0 OR max_hp_value < 1 OR current_hp_value > max_hp_value THEN
        RAISE EXCEPTION 'Invalid token HP' USING ERRCODE = '22023';
      END IF;
    END IF;

    INSERT INTO public.tokens (scene_id, campaign_id, character_id, entity_id, owner_id,
      name, x, y, size, hp_current, hp_max, image_url, color)
    VALUES (p_scene_id, actor.campaign_id, requested.character_id, requested.entity_id, owner_id_value,
      btrim(requested.name), requested.x, requested.y, coalesce(requested.size, 1),
      current_hp_value, max_hp_value, requested.image_url, coalesce(requested.color, '#6366f1'))
    RETURNING id INTO created_id;
    RETURN created_id;
  END
  $function$;

  CREATE FUNCTION public.p03_change_token_link(
    p_token_id uuid, p_scene_id uuid, p_expected_character_id uuid, p_character_id uuid, p_delete boolean DEFAULT false
  )
  RETURNS boolean
  LANGUAGE plpgsql SECURITY DEFINER
  SET search_path = ''
  AS $function$
  DECLARE
    actor record;
    observed_link uuid;
    locked_link uuid;
    new_hp record;
  BEGIN
    SELECT * INTO STRICT actor FROM dm_hp.scene_actor(p_scene_id);
    IF NOT actor.is_dm THEN
      RAISE EXCEPTION 'Token link access denied' USING ERRCODE = '42501';
    END IF;
    IF p_delete IS NULL OR (p_delete AND p_character_id IS NOT NULL) THEN
      RAISE EXCEPTION 'Invalid token link request' USING ERRCODE = '22023';
    END IF;
    SELECT character_id INTO observed_link FROM public.tokens
    WHERE id = p_token_id AND scene_id = p_scene_id AND campaign_id = actor.campaign_id;
    IF NOT FOUND OR observed_link IS DISTINCT FROM p_expected_character_id THEN
      RAISE EXCEPTION 'Token link changed' USING ERRCODE = '40001';
    END IF;
    PERFORM 1 FROM public.characters
    WHERE campaign_id = actor.campaign_id AND id IN (observed_link, p_character_id)
    ORDER BY id FOR UPDATE;
    IF p_character_id IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM public.characters WHERE id = p_character_id AND campaign_id = actor.campaign_id
    ) THEN
      RAISE EXCEPTION 'Character link denied' USING ERRCODE = '42501';
    END IF;

    SELECT character_id INTO locked_link FROM public.tokens
    WHERE id = p_token_id AND scene_id = p_scene_id AND campaign_id = actor.campaign_id FOR UPDATE;
    IF NOT FOUND OR locked_link IS DISTINCT FROM observed_link THEN
      RAISE EXCEPTION 'Token link changed' USING ERRCODE = '40001';
    END IF;

    IF p_delete THEN
      DELETE FROM public.tokens WHERE id = p_token_id;
    ELSIF p_character_id IS NULL THEN
      UPDATE public.tokens SET character_id = NULL WHERE id = p_token_id;
    ELSE
      SELECT * INTO STRICT new_hp FROM dm_hp.lock_linked_hp(p_character_id, actor.campaign_id);
      UPDATE public.tokens SET character_id = p_character_id,
        hp_current = new_hp.current_hp, hp_max = new_hp.max_hp WHERE id = p_token_id;
    END IF;
    RETURN true;
  END
  $function$;

  CREATE FUNCTION dm_hp.guard_token_writes()
  RETURNS trigger LANGUAGE plpgsql SET search_path = ''
  AS $function$
  BEGIN
    IF current_user IN ('anon', 'authenticated', 'service_role') THEN
      IF TG_OP = 'INSERT' THEN
        IF NEW.character_id IS NOT NULL OR NEW.hp_current IS NOT NULL OR NEW.hp_max IS NOT NULL THEN
          RAISE EXCEPTION 'Use the coordinated token API' USING ERRCODE = '42501';
        END IF;
      ELSIF TG_OP = 'DELETE' THEN
        IF OLD.character_id IS NOT NULL THEN
          RAISE EXCEPTION 'Use the coordinated token API' USING ERRCODE = '42501';
        END IF;
      ELSIF ROW(NEW.character_id, NEW.hp_current, NEW.hp_max, NEW.scene_id, NEW.campaign_id)
          IS DISTINCT FROM ROW(OLD.character_id, OLD.hp_current, OLD.hp_max, OLD.scene_id, OLD.campaign_id) THEN
        RAISE EXCEPTION 'Use the coordinated token API' USING ERRCODE = '42501';
      END IF;
    END IF;
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
  END
  $function$;

  CREATE FUNCTION dm_hp.guard_character_writes()
  RETURNS trigger LANGUAGE plpgsql SET search_path = ''
  AS $function$
  BEGIN
    IF current_user IN ('anon', 'authenticated', 'service_role')
       AND (NEW.data_json -> 'hp') IS DISTINCT FROM (OLD.data_json -> 'hp') THEN
      RAISE EXCEPTION 'Use the coordinated character API' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END
  $function$;

  REVOKE ALL ON FUNCTION dm_hp.scene_actor(uuid), dm_hp.guard_token_writes(),
    dm_hp.guard_character_writes() FROM PUBLIC, anon, authenticated, service_role;
  REVOKE ALL ON FUNCTION public.p03_create_token(uuid, jsonb),
    public.p03_change_token_link(uuid, uuid, uuid, uuid, boolean)
    FROM PUBLIC, anon, authenticated, service_role;
  GRANT EXECUTE ON FUNCTION public.p03_create_token(uuid, jsonb),
    public.p03_change_token_link(uuid, uuid, uuid, uuid, boolean) TO authenticated;

  CREATE TRIGGER p03_token_write_guard BEFORE INSERT OR UPDATE OR DELETE ON public.tokens
    FOR EACH ROW EXECUTE FUNCTION dm_hp.guard_token_writes();
  CREATE TRIGGER p03_character_write_guard BEFORE UPDATE OF data_json ON public.characters
    FOR EACH ROW EXECUTE FUNCTION dm_hp.guard_character_writes();
  ALTER TABLE public.tokens DISABLE TRIGGER p03_token_write_guard;
  ALTER TABLE public.characters DISABLE TRIGGER p03_character_write_guard;
  NOTIFY pgrst, 'reload schema';
END
$migration$;
