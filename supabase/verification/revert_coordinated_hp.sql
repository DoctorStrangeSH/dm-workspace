-- Rollback of the additive HP API before switching application callers.
BEGIN;
DROP FUNCTION public.p03_apply_token_hp(uuid, uuid, integer, text, integer);
DROP FUNCTION public.p03_save_character_hp(uuid, uuid, jsonb, jsonb);
DROP FUNCTION
  dm_hp.coordinated_linked_hp(uuid, integer, text, integer),
  dm_hp.coordinated_standalone_hp(uuid, integer, text, integer),
  dm_hp.coordinated_character_save(uuid, uuid, jsonb, jsonb),
  dm_hp.lock_linked_hp(uuid, uuid),
  dm_hp.read_hp_pair(jsonb),
  dm_hp.apply_hp_value(integer, integer, integer, text, integer),
  dm_hp.may_change_token_hp(uuid, uuid, uuid);
DROP SCHEMA dm_hp;
NOTIFY pgrst, 'reload schema';
COMMIT;
