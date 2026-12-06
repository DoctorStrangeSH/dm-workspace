-- Candidate API for the disposable Supabase stack.
BEGIN;
DO $guard$
BEGIN
  IF current_database() <> 'postgres'
     OR inet_server_addr() IS DISTINCT FROM '127.0.0.1'::inet
     OR current_setting('hp_lab.isolated', true) IS DISTINCT FROM 'disposable-supabase-stack'
  THEN
    RAISE EXCEPTION 'Refusing non-isolated HP API target';
  END IF;
END
$guard$;

CREATE FUNCTION hp_lab.may_change_token_hp(actor_id uuid, target_id uuid, target_campaign uuid)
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
REVOKE ALL ON FUNCTION hp_lab.may_change_token_hp(uuid, uuid, uuid)
FROM PUBLIC, anon, authenticated, service_role;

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
  IF NOT FOUND OR NOT hp_lab.may_change_token_hp(actor_id, p_token_id, target_campaign) THEN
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
    PERFORM hp_lab.lock_linked_hp(linked_character, target_campaign);
  END IF;
  SELECT token.character_id INTO locked_link FROM public.tokens AS token
  WHERE token.id = p_token_id AND token.scene_id = p_scene_id AND token.campaign_id = target_campaign
  FOR UPDATE;
  IF NOT FOUND OR locked_link IS DISTINCT FROM linked_character THEN
    RAISE EXCEPTION 'Token link or scene changed' USING ERRCODE = '40001';
  END IF;

  PERFORM 1 FROM public.token_owners
  WHERE token_id = p_token_id AND campaign_id = target_campaign AND user_id = actor_id FOR SHARE;
  IF NOT hp_lab.may_change_token_hp(actor_id, p_token_id, target_campaign) THEN
    RAISE EXCEPTION 'Token HP access denied' USING ERRCODE = '42501';
  END IF;

  IF linked_character IS NULL THEN
    RETURN hp_lab.coordinated_standalone_hp(p_token_id, p_amount, p_mode, p_expected_hp);
  END IF;
  RETURN hp_lab.coordinated_linked_hp(p_token_id, p_amount, p_mode, p_expected_hp);
END
$function$;

REVOKE ALL ON FUNCTION public.p03_apply_token_hp(uuid, uuid, integer, text, integer)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.p03_apply_token_hp(uuid, uuid, integer, text, integer)
TO authenticated;
NOTIFY pgrst, 'reload schema';
COMMIT;
