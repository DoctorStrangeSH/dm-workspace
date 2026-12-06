BEGIN;
ALTER TABLE public.tokens ENABLE TRIGGER p03_token_write_guard;
ALTER TABLE public.characters ENABLE TRIGGER p03_character_write_guard;
REVOKE EXECUTE ON FUNCTION public.apply_token_hp_atomic(uuid, uuid, integer, text, integer)
FROM PUBLIC, anon, authenticated, service_role;
NOTIFY pgrst, 'reload schema';
COMMIT;
