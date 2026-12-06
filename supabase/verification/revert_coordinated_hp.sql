-- Restore the legacy app path before rolling back an activated HP API.
BEGIN;
DO $rollback$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_trigger WHERE tgrelid = 'public.tokens'::regclass
      AND tgname = 'p03_token_write_guard' AND tgenabled <> 'D'
  ) THEN
    GRANT EXECUTE ON FUNCTION public.apply_token_hp_atomic(uuid, uuid, integer, text, integer)
    TO authenticated;
  END IF;
END
$rollback$;
DROP TRIGGER p03_token_write_guard ON public.tokens;
DROP TRIGGER p03_character_write_guard ON public.characters;
DROP FUNCTION public.p03_create_token(uuid, jsonb);
DROP FUNCTION public.p03_change_token_link(uuid, uuid, uuid, uuid, boolean);
DROP FUNCTION public.p03_apply_token_hp(uuid, uuid, integer, text, integer);
DROP FUNCTION public.p03_save_character_hp(uuid, uuid, jsonb, jsonb);
DROP FUNCTION
  dm_hp.coordinated_linked_hp(uuid, integer, text, integer),
  dm_hp.coordinated_standalone_hp(uuid, integer, text, integer),
  dm_hp.coordinated_character_save(uuid, uuid, jsonb, jsonb),
  dm_hp.lock_linked_hp(uuid, uuid),
  dm_hp.read_hp_pair(jsonb),
  dm_hp.apply_hp_value(integer, integer, integer, text, integer),
  dm_hp.may_change_token_hp(uuid, uuid, uuid),
  dm_hp.scene_actor(uuid),
  dm_hp.guard_token_writes(),
  dm_hp.guard_character_writes();
DROP SCHEMA dm_hp;
NOTIFY pgrst, 'reload schema';
COMMIT;
