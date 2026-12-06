-- Schema-only DEV checkpoint reviewed for publication on 2026-12-06.
-- Supabase initializes auth, storage, realtime, extensions and roles first.
SET LOCAL check_function_bodies = off;

COMMENT ON SCHEMA "public" IS 'standard public schema';

REVOKE ALL ON SCHEMA "public" FROM PUBLIC;

GRANT USAGE ON SCHEMA "public" TO PUBLIC;

REVOKE ALL ON SCHEMA "public" FROM "anon";

GRANT USAGE ON SCHEMA "public" TO "anon";

REVOKE ALL ON SCHEMA "public" FROM "authenticated";

GRANT USAGE ON SCHEMA "public" TO "authenticated";

REVOKE ALL ON SCHEMA "public" FROM "pg_database_owner";

GRANT CREATE, USAGE ON SCHEMA "public" TO "pg_database_owner";

REVOKE ALL ON SCHEMA "public" FROM "postgres";

GRANT USAGE ON SCHEMA "public" TO "postgres";

REVOKE ALL ON SCHEMA "public" FROM "service_role";

GRANT USAGE ON SCHEMA "public" TO "service_role";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" REVOKE ALL ON SEQUENCES FROM "anon";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" REVOKE ALL ON SEQUENCES FROM "authenticated";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" REVOKE ALL ON SEQUENCES FROM "service_role";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" REVOKE ALL ON FUNCTIONS FROM "anon";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" REVOKE ALL ON FUNCTIONS FROM "authenticated";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" REVOKE ALL ON FUNCTIONS FROM "service_role";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" REVOKE ALL ON TABLES FROM "anon";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" REVOKE ALL ON TABLES FROM "authenticated";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" REVOKE ALL ON TABLES FROM "service_role";

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

COMMENT ON EXTENSION "pgcrypto" IS 'cryptographic functions';

CREATE EXTENSION IF NOT EXISTS "uuid-ossp" WITH SCHEMA extensions;

COMMENT ON EXTENSION "uuid-ossp" IS 'generate universally unique identifiers (UUIDs)';

CREATE TYPE "public"."campaign_role" AS ENUM (
  'dm',
  'player'
);

CREATE TYPE "public"."entity_type" AS ENUM (
  'npc',
  'location',
  'item',
  'monster',
  'faction',
  'quest',
  'note'
);

CREATE TYPE "public"."relation_type" AS ENUM (
  'member_of',
  'leader_of',
  'located_in',
  'owns',
  'quest_giver',
  'quest_target',
  'ally_of',
  'enemy_of',
  'parent_of',
  'related_to'
);

CREATE TABLE public.campaign_members (id uuid NOT NULL DEFAULT gen_random_uuid(), campaign_id uuid NOT NULL, user_id uuid NOT NULL, CONSTRAINT campaign_members_campaign_id_user_id_key UNIQUE (campaign_id, user_id), CONSTRAINT campaign_members_pkey PRIMARY KEY (id));

CREATE TABLE "public"."campaigns_genre_backup" (
  "id"    uuid,
  "genre" text
);

CREATE TABLE public.campaigns (id uuid NOT NULL DEFAULT gen_random_uuid(), name text NOT NULL, genre text, description text, owner_id uuid NOT NULL, invite_code text DEFAULT substring(md5(CAST(random() AS text)), 1, 8), created_at timestamp with time zone DEFAULT now(), updated_at timestamp with time zone DEFAULT now(), CONSTRAINT campaigns_invite_code_key UNIQUE (invite_code), CONSTRAINT campaigns_pkey PRIMARY KEY (id));

CREATE TABLE public.chapters (id uuid NOT NULL DEFAULT gen_random_uuid(), campaign_id uuid NOT NULL, title text NOT NULL, content_md text NOT NULL DEFAULT CAST('' AS text), order_index integer NOT NULL DEFAULT 0, is_visible_to_players boolean NOT NULL DEFAULT FALSE, created_at timestamp with time zone DEFAULT now(), updated_at timestamp with time zone DEFAULT now(), CONSTRAINT chapters_pkey PRIMARY KEY (id));

CREATE TABLE public.characters (id uuid NOT NULL DEFAULT gen_random_uuid(), campaign_id uuid NOT NULL, user_id uuid NOT NULL, name text NOT NULL, data_json jsonb NOT NULL DEFAULT CAST('{}' AS jsonb), is_active boolean NOT NULL DEFAULT TRUE, is_visible_to_party boolean NOT NULL DEFAULT TRUE, created_at timestamp with time zone NOT NULL DEFAULT now(), updated_at timestamp with time zone NOT NULL DEFAULT now(), CONSTRAINT character_name_max_length CHECK (length(name) <= 150), CONSTRAINT character_name_not_empty CHECK (length(pg_catalog.btrim(name)) > 0), CONSTRAINT characters_pkey PRIMARY KEY (id));

CREATE TABLE public.entities (id uuid NOT NULL DEFAULT gen_random_uuid(), campaign_id uuid NOT NULL, CONSTRAINT entities_pkey PRIMARY KEY (id));

CREATE TABLE public.entity_relations (id uuid NOT NULL DEFAULT gen_random_uuid(), campaign_id uuid NOT NULL, source_id uuid NOT NULL, target_id uuid NOT NULL, CONSTRAINT entity_relations_pkey PRIMARY KEY (id), CONSTRAINT no_self_relation CHECK (source_id <> target_id));

CREATE TABLE public.entity_tags (entity_id uuid NOT NULL, tag_id uuid NOT NULL, created_at timestamp with time zone NOT NULL DEFAULT now(), CONSTRAINT entity_tags_pkey PRIMARY KEY (entity_id, tag_id));

CREATE TABLE public.entity_templates (id uuid NOT NULL DEFAULT gen_random_uuid(), campaign_id uuid, CONSTRAINT entity_templates_pkey PRIMARY KEY (id));

CREATE TABLE public.fog_areas (id uuid NOT NULL DEFAULT gen_random_uuid(), scene_id uuid NOT NULL, campaign_id uuid NOT NULL, x integer NOT NULL, y integer NOT NULL, width integer NOT NULL, height integer NOT NULL, is_revealed boolean NOT NULL DEFAULT TRUE, created_at timestamp with time zone NOT NULL DEFAULT now(), CONSTRAINT fog_areas_pkey PRIMARY KEY (id));

CREATE TABLE public.handouts (id uuid NOT NULL DEFAULT gen_random_uuid(), campaign_id uuid NOT NULL, name text NOT NULL, image_url text NOT NULL, is_visible boolean NOT NULL DEFAULT FALSE, created_at timestamp with time zone NOT NULL DEFAULT now(), CONSTRAINT handout_name_not_empty CHECK (length(pg_catalog.btrim(name)) > 0), CONSTRAINT handouts_pkey PRIMARY KEY (id));

CREATE TABLE public.initiative (id uuid NOT NULL DEFAULT gen_random_uuid(), scene_id uuid NOT NULL, token_id uuid NOT NULL, initiative integer NOT NULL, turn_order integer NOT NULL, is_current boolean NOT NULL DEFAULT FALSE, created_at timestamp with time zone NOT NULL DEFAULT now(), campaign_id uuid NOT NULL, CONSTRAINT initiative_pkey PRIMARY KEY (id), CONSTRAINT initiative_token_unique UNIQUE (scene_id, token_id));

CREATE TABLE public.messages (id uuid NOT NULL DEFAULT gen_random_uuid(), campaign_id uuid NOT NULL, user_id uuid NOT NULL, content text NOT NULL, type text NOT NULL DEFAULT CAST('text' AS text), metadata jsonb DEFAULT CAST('{}' AS jsonb), created_at timestamp with time zone NOT NULL DEFAULT now(), CONSTRAINT message_content_max_length CHECK (length(content) <= 5000), CONSTRAINT message_content_not_empty CHECK (length(pg_catalog.btrim(content)) > 0), CONSTRAINT message_type_valid CHECK (type = ANY(ARRAY[CAST('text' AS text), CAST('roll' AS text), CAST('system' AS text), CAST('whisper' AS text)])), CONSTRAINT messages_pkey PRIMARY KEY (id));

CREATE TABLE public.music_player_state (campaign_id uuid NOT NULL, current_track_id uuid, is_playing boolean NOT NULL DEFAULT FALSE, position_seconds integer NOT NULL DEFAULT 0, volume integer NOT NULL DEFAULT 50, updated_at timestamp with time zone NOT NULL DEFAULT now(), CONSTRAINT music_player_state_pkey PRIMARY KEY (campaign_id));

CREATE TABLE public.playlists (id uuid NOT NULL DEFAULT gen_random_uuid(), campaign_id uuid NOT NULL, name text NOT NULL, is_active boolean NOT NULL DEFAULT FALSE, created_at timestamp with time zone NOT NULL DEFAULT now(), updated_at timestamp with time zone NOT NULL DEFAULT now(), CONSTRAINT playlist_name_not_empty CHECK (length(pg_catalog.btrim(name)) > 0), CONSTRAINT playlists_pkey PRIMARY KEY (id));

CREATE TABLE public.profiles (id uuid NOT NULL, username text NOT NULL, display_name text, avatar_url text, created_at timestamp with time zone DEFAULT now(), CONSTRAINT profiles_pkey PRIMARY KEY (id), CONSTRAINT profiles_username_key UNIQUE (username));

CREATE TABLE public.scene_walls (id uuid NOT NULL DEFAULT gen_random_uuid(), scene_id uuid NOT NULL, campaign_id uuid NOT NULL, x1 numeric(10, 2) NOT NULL, y1 numeric(10, 2) NOT NULL, x2 numeric(10, 2) NOT NULL, y2 numeric(10, 2) NOT NULL, color text NOT NULL DEFAULT CAST('#ef4444' AS text), created_by uuid NOT NULL, created_at timestamp with time zone NOT NULL DEFAULT now(), CONSTRAINT scene_walls_pkey PRIMARY KEY (id));

CREATE TABLE public.scenes (id uuid NOT NULL DEFAULT gen_random_uuid(), campaign_id uuid NOT NULL, name text NOT NULL, image_url text, grid_type text NOT NULL DEFAULT CAST('square' AS text), grid_size integer NOT NULL DEFAULT 50, width integer NOT NULL DEFAULT 30, height integer NOT NULL DEFAULT 20, is_active boolean NOT NULL DEFAULT FALSE, fog_enabled boolean NOT NULL DEFAULT FALSE, created_at timestamp with time zone NOT NULL DEFAULT now(), updated_at timestamp with time zone NOT NULL DEFAULT now(), CONSTRAINT scene_dimensions_positive CHECK (width > 0 AND height > 0), CONSTRAINT scene_grid_size_positive CHECK (grid_size > 0), CONSTRAINT scene_grid_type_valid CHECK (grid_type = ANY(ARRAY[CAST('square' AS text), CAST('hex' AS text), CAST('none' AS text)])), CONSTRAINT scene_name_not_empty CHECK (length(pg_catalog.btrim(name)) > 0), CONSTRAINT scenes_pkey PRIMARY KEY (id));

CREATE TABLE public.session_logs (id uuid NOT NULL DEFAULT gen_random_uuid(), campaign_id uuid NOT NULL, actor_id uuid, event_type text NOT NULL, description text NOT NULL, metadata jsonb DEFAULT CAST('{}' AS jsonb), created_at timestamp with time zone NOT NULL DEFAULT now(), CONSTRAINT session_logs_pkey PRIMARY KEY (id));

CREATE TABLE public.session_recaps (session_id uuid NOT NULL, events text NOT NULL DEFAULT CAST('' AS text), decisions text NOT NULL DEFAULT CAST('' AS text), next_steps text NOT NULL DEFAULT CAST('' AS text), published boolean NOT NULL DEFAULT FALSE, revision integer NOT NULL DEFAULT 1, CONSTRAINT session_recaps_check CHECK (btrim(events) <> CAST('' AS text) OR btrim(decisions) <> CAST('' AS text) OR btrim(next_steps) <> CAST('' AS text)), CONSTRAINT session_recaps_decisions_check CHECK (char_length(decisions) <= 2000), CONSTRAINT session_recaps_events_check CHECK (char_length(events) <= 2000), CONSTRAINT session_recaps_next_steps_check CHECK (char_length(next_steps) <= 2000), CONSTRAINT session_recaps_pkey PRIMARY KEY (session_id), CONSTRAINT session_recaps_revision_check CHECK (revision > 0));

CREATE TABLE public.session_rsvp (id uuid NOT NULL DEFAULT gen_random_uuid(), session_id uuid NOT NULL, user_id uuid NOT NULL, status text NOT NULL, updated_at timestamp with time zone NOT NULL DEFAULT now(), CONSTRAINT session_rsvp_pkey PRIMARY KEY (id), CONSTRAINT session_rsvp_session_id_user_id_key UNIQUE (session_id, user_id), CONSTRAINT session_rsvp_status_check CHECK (status = ANY(ARRAY[CAST('yes' AS text), CAST('no' AS text), CAST('maybe' AS text)])));

CREATE TABLE public.sessions (id uuid NOT NULL DEFAULT gen_random_uuid(), campaign_id uuid NOT NULL, title text NOT NULL, description text, starts_at timestamp with time zone NOT NULL, duration_minutes integer NOT NULL DEFAULT 180, created_by uuid NOT NULL, created_at timestamp with time zone NOT NULL DEFAULT now(), CONSTRAINT sessions_pkey PRIMARY KEY (id));

CREATE TABLE "public"."srd_backgrounds" (
  "key"        text                     NOT NULL,
  "name"       text                     NOT NULL,
  "name_ru"    text,
  "data"       jsonb                    NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now(),
  CONSTRAINT "srd_backgrounds_pkey" PRIMARY KEY (key)
);

CREATE TABLE "public"."srd_classes" (
  "key"        text                     NOT NULL,
  "name"       text                     NOT NULL,
  "name_ru"    text,
  "data"       jsonb                    NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now(),
  CONSTRAINT "srd_classes_pkey" PRIMARY KEY (key)
);

CREATE TABLE "public"."srd_items" (
  "key"        text                     NOT NULL,
  "name"       text                     NOT NULL,
  "name_ru"    text,
  "data"       jsonb                    NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now(),
  CONSTRAINT "srd_items_pkey" PRIMARY KEY (key)
);

CREATE TABLE "public"."srd_monsters" (
  "key"        text                     NOT NULL,
  "name"       text                     NOT NULL,
  "name_ru"    text,
  "data"       jsonb                    NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now(),
  CONSTRAINT "srd_monsters_pkey" PRIMARY KEY (key)
);

CREATE TABLE "public"."srd_species" (
  "key"        text                     NOT NULL,
  "name"       text                     NOT NULL,
  "name_ru"    text,
  "data"       jsonb                    NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now(),
  CONSTRAINT "srd_species_pkey" PRIMARY KEY (key)
);

CREATE TABLE "public"."srd_spells" (
  "key"        text                     NOT NULL,
  "name"       text                     NOT NULL,
  "name_ru"    text,
  "data"       jsonb                    NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now(),
  CONSTRAINT "srd_spells_pkey" PRIMARY KEY (key)
);

CREATE TABLE public.summon_requests (id uuid NOT NULL DEFAULT gen_random_uuid(), campaign_id uuid NOT NULL, scene_id uuid NOT NULL, requester_id uuid NOT NULL, monster_name text NOT NULL, monster_entity_id uuid, monster_count integer NOT NULL DEFAULT 1, status text NOT NULL DEFAULT CAST('pending' AS text), resolved_by uuid, resolved_at timestamp with time zone, created_at timestamp with time zone NOT NULL DEFAULT now(), CONSTRAINT summon_requests_monster_count_check CHECK (monster_count >= 1 AND monster_count <= 20), CONSTRAINT summon_requests_pkey PRIMARY KEY (id), CONSTRAINT summon_requests_status_check CHECK (status = ANY(ARRAY[CAST('pending' AS text), CAST('approved' AS text), CAST('rejected' AS text)])));

CREATE TABLE public.tags (id uuid NOT NULL DEFAULT gen_random_uuid(), campaign_id uuid NOT NULL, name text NOT NULL, color text NOT NULL DEFAULT CAST('#6366f1' AS text), created_at timestamp with time zone NOT NULL DEFAULT now(), CONSTRAINT tags_campaign_id_name_key UNIQUE (campaign_id, name), CONSTRAINT tags_name_max_length CHECK (length(name) <= 40), CONSTRAINT tags_name_not_empty CHECK (length(pg_catalog.btrim(name)) > 0), CONSTRAINT tags_pkey PRIMARY KEY (id));

CREATE TABLE public.token_owners (token_id uuid NOT NULL, user_id uuid NOT NULL, campaign_id uuid NOT NULL, added_by uuid NOT NULL, created_at timestamp with time zone NOT NULL DEFAULT now(), CONSTRAINT token_owners_pkey PRIMARY KEY (token_id, user_id));

CREATE TABLE public.tokens (id uuid NOT NULL DEFAULT gen_random_uuid(), scene_id uuid NOT NULL, entity_id uuid, character_id uuid, owner_id uuid, name text NOT NULL, image_url text, x integer NOT NULL DEFAULT 0, y integer NOT NULL DEFAULT 0, size integer NOT NULL DEFAULT 1, hp_current integer, hp_max integer, conditions jsonb NOT NULL DEFAULT CAST('[]' AS jsonb), color text NOT NULL DEFAULT CAST('#6366f1' AS text), is_hidden boolean NOT NULL DEFAULT FALSE, created_at timestamp with time zone NOT NULL DEFAULT now(), updated_at timestamp with time zone NOT NULL DEFAULT now(), campaign_id uuid NOT NULL, CONSTRAINT token_name_not_empty CHECK (length(pg_catalog.btrim(name)) > 0), CONSTRAINT token_size_positive CHECK (size > 0 AND size <= 10), CONSTRAINT tokens_pkey PRIMARY KEY (id));

CREATE TABLE public.tracks (id uuid NOT NULL DEFAULT gen_random_uuid(), playlist_id uuid NOT NULL, campaign_id uuid NOT NULL, name text NOT NULL, audio_url text NOT NULL, duration integer, order_index integer NOT NULL DEFAULT 0, created_at timestamp with time zone NOT NULL DEFAULT now(), CONSTRAINT tracks_pkey PRIMARY KEY (id));

CREATE TABLE public.user_settings (user_id uuid NOT NULL, theme text NOT NULL DEFAULT CAST('dark' AS text), updated_at timestamp with time zone NOT NULL DEFAULT now(), CONSTRAINT theme_valid CHECK (theme = ANY(ARRAY[CAST('dark' AS text), CAST('light' AS text), CAST('system' AS text)])), CONSTRAINT user_settings_pkey PRIMARY KEY (user_id));

CREATE OR REPLACE FUNCTION public.apply_token_hp_atomic (
  p_token_id    uuid,
  p_scene_id    uuid,
  p_amount      integer,
  p_mode        text,
  p_expected_hp integer DEFAULT NULL::integer
)
  RETURNS integer
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO ''
  AS $function$
          DECLARE
            v_user uuid := auth.uid();
              v_token public.tokens%ROWTYPE;
                v_char public.characters%ROWTYPE;
                  v_new integer;
                    v_char_hp jsonb;
                      v_hp_max integer;
                        v_current integer;
                        BEGIN
                          IF v_user IS NULL THEN
                              RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
                                END IF;
                                  IF p_token_id IS NULL OR p_scene_id IS NULL OR p_amount IS NULL
                                       OR p_amount < 0 OR p_amount > 1000000
                                            OR p_mode IS NULL OR p_mode NOT IN ('damage', 'heal', 'set') THEN
                                                RAISE EXCEPTION 'Invalid HP request' USING ERRCODE = '22023';
                                                  END IF;

                                                    -- Hold the token row lock across computation and both writes.
                                                      SELECT t.* INTO v_token
                                                        FROM public.tokens t
                                                          JOIN public.scenes s ON s.id = t.scene_id AND s.campaign_id = t.campaign_id
                                                            WHERE t.id = p_token_id AND t.scene_id = p_scene_id
                                                              FOR UPDATE OF t;
                                                                IF NOT FOUND THEN
                                                                    RAISE EXCEPTION 'Token not found' USING ERRCODE = 'P0002';
                                                                      END IF;

                                                                        -- Explicit permissions required under SECURITY DEFINER.
                                                                          IF NOT EXISTS (
                                                                              SELECT 1 FROM public.campaign_members m
                                                                                  WHERE m.campaign_id = v_token.campaign_id AND m.user_id = v_user
                                                                                        AND (
                                                                                                (m.role = 'dm' AND EXISTS (
                                                                                                          SELECT 1 FROM public.campaigns cp
                                                                                                                    WHERE cp.id = v_token.campaign_id AND cp.owner_id = v_user
                                                                                                                            ))
                                                                                                                                    OR v_token.owner_id = v_user
                                                                                                                                            OR EXISTS (
                                                                                                                                                      SELECT 1 FROM public.token_owners o
                                                                                                                                                                WHERE o.token_id = v_token.id
                                                                                                                                                                            AND o.campaign_id = v_token.campaign_id
                                                                                                                                                                                        AND o.user_id = v_user
                                                                                                                                                                                                )
                                                                                                                                                                                                      )
                                                                                                                                                                                                        ) THEN
                                                                                                                                                                                                            RAISE EXCEPTION 'Insufficient permissions' USING ERRCODE = '42501';
                                                                                                                                                                                                              END IF;

                                                                                                                                                                                                                IF v_token.hp_current IS NULL OR v_token.hp_max IS NULL
                                                                                                                                                                                                                    OR v_token.hp_max <= 0 OR v_token.hp_current < 0
                                                                                                                                                                                                                        OR v_token.hp_current > v_token.hp_max THEN
                                                                                                                                                                                                                            RAISE EXCEPTION 'Invalid token HP' USING ERRCODE = '22023';
                                                                                                                                                                                                                              END IF;
                                                                                                                                                                                                                                IF p_expected_hp IS NOT NULL AND (p_expected_hp < 0 OR p_expected_hp > v_token.hp_max) THEN
                                                                                                                                                                                                                                    RAISE EXCEPTION 'Invalid expected HP' USING ERRCODE = '22023';
                                                                                                                                                                                                                                      END IF;
                                                                                                                                                                                                                                        IF p_mode = 'set' AND p_expected_hp IS NULL THEN
                                                                                                                                                                                                                                            RAISE EXCEPTION 'Setting HP requires expected current HP' USING ERRCODE = '22023';
                                                                                                                                                                                                                                              END IF;
                                                                                                                                                                                                                                                IF p_expected_hp IS NOT NULL AND v_token.hp_current <> p_expected_hp THEN
                                                                                                                                                                                                                                                    RAISE EXCEPTION 'HP changed; retry' USING ERRCODE = '40001';
                                                                                                                                                                                                                                                      END IF;

                                                                                                                                                                                                                                                        IF v_token.character_id IS NOT NULL THEN
                                                                                                                                                                                                                                                            SELECT c.* INTO v_char FROM public.characters c
                                                                                                                                                                                                                                                                  WHERE c.id = v_token.character_id AND c.campaign_id = v_token.campaign_id
                                                                                                                                                                                                                                                                        FOR UPDATE;
                                                                                                                                                                                                                                                                            IF NOT FOUND THEN
                                                                                                                                                                                                                                                                                  RAISE EXCEPTION 'Linked character not found' USING ERRCODE = 'P0002';
                                                                                                                                                                                                                                                                                      END IF;

                                                                                                                                                                                                                                                                                          v_char_hp := v_char.data_json -> 'hp';
                                                                                                                                                                                                                                                                                              -- Require integral JSON numbers, not coercion of malformed strings.
                                                                                                                                                                                                                                                                                                  IF jsonb_typeof(v_char_hp) <> 'object'
                                                                                                                                                                                                                                                                                                        OR jsonb_typeof(v_char_hp -> 'current') <> 'number'
                                                                                                                                                                                                                                                                                                              OR jsonb_typeof(v_char_hp -> 'max') <> 'number'
                                                                                                                                                                                                                                                                                                                    OR (v_char_hp ->> 'current') !~ '^[0-9]+$'
                                                                                                                                                                                                                                                                                                                          OR (v_char_hp ->> 'max') !~ '^[0-9]+$' THEN
                                                                                                                                                                                                                                                                                                                                RAISE EXCEPTION 'Invalid linked character HP' USING ERRCODE = '22023';
                                                                                                                                                                                                                                                                                                                                    END IF;
                                                                                                                                                                                                                                                                                                                                        IF length(v_char_hp ->> 'current') > 10 OR length(v_char_hp ->> 'max') > 10 THEN
                                                                                                                                                                                                                                                                                                                                              RAISE EXCEPTION 'Linked character HP out of integer range' USING ERRCODE = '22023';
                                                                                                                                                                                                                                                                                                                                                  END IF;
                                                                                                                                                                                                                                                                                                                                                      -- Even ten digits may exceed int4; validate numeric range before casting.
                                                                                                                                                                                                                                                                                                                                                          IF (v_char_hp ->> 'current')::numeric > 2147483647
                                                                                                                                                                                                                                                                                                                                                                OR (v_char_hp ->> 'max')::numeric > 2147483647 THEN
                                                                                                                                                                                                                                                                                                                                                                      RAISE EXCEPTION 'Linked character HP out of integer range' USING ERRCODE = '22023';
                                                                                                                                                                                                                                                                                                                                                                          END IF;
                                                                                                                                                                                                                                                                                                                                                                              v_current := (v_char_hp ->> 'current')::integer;
                                                                                                                                                                                                                                                                                                                                                                                  v_hp_max := (v_char_hp ->> 'max')::integer;
                                                                                                                                                                                                                                                                                                                                                                                      IF v_hp_max <= 0 OR v_current < 0 OR v_current > v_hp_max
                                                                                                                                                                                                                                                                                                                                                                                            OR v_hp_max <> v_token.hp_max OR v_current <> v_token.hp_current THEN
                                                                                                                                                                                                                                                                                                                                                                                                  RAISE EXCEPTION 'Token and character HP disagree' USING ERRCODE = '22023';
                                                                                                                                                                                                                                                                                                                                                                                                      END IF;
                                                                                                                                                                                                                                                                                                                                                                                                        END IF;

                                                                                                                                                                                                                                                                                                                                                                                                          IF p_mode = 'damage' THEN
                                                                                                                                                                                                                                                                                                                                                                                                              v_new := GREATEST(0, v_token.hp_current - p_amount);
                                                                                                                                                                                                                                                                                                                                                                                                                ELSIF p_mode = 'heal' THEN
                                                                                                                                                                                                                                                                                                                                                                                                                    v_new := LEAST(v_token.hp_max, v_token.hp_current::bigint + p_amount)::integer;
                                                                                                                                                                                                                                                                                                                                                                                                                      ELSE
                                                                                                                                                                                                                                                                                                                                                                                                                          v_new := LEAST(v_token.hp_max, p_amount);
                                                                                                                                                                                                                                                                                                                                                                                                                            END IF;

                                                                                                                                                                                                                                                                                                                                                                                                                              -- Locking both rows guarantees consistency only among writers that use this RPC.
                                                                                                                                                                                                                                                                                                                                                                                                                                -- Fail closed on a partial update rather than falsely reporting success.
                                                                                                                                                                                                                                                                                                                                                                                                                                  UPDATE public.tokens SET hp_current = v_new WHERE id = v_token.id;
                                                                                                                                                                                                                                                                                                                                                                                                                                    IF NOT FOUND THEN
                                                                                                                                                                                                                                                                                                                                                                                                                                        RAISE EXCEPTION 'Token disappeared during HP update' USING ERRCODE = 'P0002';
                                                                                                                                                                                                                                                                                                                                                                                                                                          END IF;
                                                                                                                                                                                                                                                                                                                                                                                                                                            IF v_token.character_id IS NOT NULL THEN
                                                                                                                                                                                                                                                                                                                                                                                                                                                UPDATE public.characters
                                                                                                                                                                                                                                                                                                                                                                                                                                                    SET data_json = jsonb_set(data_json, '{hp,current}', to_jsonb(v_new), false)
                                                                                                                                                                                                                                                                                                                                                                                                                                                        WHERE id = v_char.id;
                                                                                                                                                                                                                                                                                                                                                                                                                                                            IF NOT FOUND THEN
                                                                                                                                                                                                                                                                                                                                                                                                                                                                  RAISE EXCEPTION 'Linked character disappeared during HP update' USING ERRCODE = 'P0002';
                                                                                                                                                                                                                                                                                                                                                                                                                                                                      END IF;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                        END IF;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                          RETURN v_new;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                          END;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                          $function$;

CREATE OR REPLACE FUNCTION public.assert_entity_link_integrity()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'pg_catalog'
  AS $function$
                                                   declare
                                                     v_invalid boolean := false;
                                                     begin
                                                       -- Check only links touched by this row. Re-read current state because
                                                         -- deferred triggers may run after several changes in one transaction.
                                                           if TG_TABLE_NAME = 'entity_relations' then
                                                               select exists (
                                                                     select 1 from public.entity_relations r
                                                                           join public.entities s on s.id = r.source_id
                                                                                 join public.entities d on d.id = r.target_id
                                                                                       where r.id = NEW.id
                                                                                               and (r.campaign_id is distinct from s.campaign_id
                                                                                                         or s.campaign_id is distinct from d.campaign_id)
                                                                                                             ) into v_invalid;
                                                                                                               elsif TG_TABLE_NAME = 'entity_tags' then
                                                                                                                   select exists (
                                                                                                                         select 1 from public.entity_tags et
                                                                                                                               join public.entities e on e.id = et.entity_id
                                                                                                                                     join public.tags t on t.id = et.tag_id
                                                                                                                                           where et.entity_id = NEW.entity_id and et.tag_id = NEW.tag_id
                                                                                                                                                   and e.campaign_id is distinct from t.campaign_id
                                                                                                                                                       ) into v_invalid;
                                                                                                                                                         elsif TG_TABLE_NAME = 'entities' then
                                                                                                                                                             select exists (
                                                                                                                                                                   select 1 from public.entity_relations r
                                                                                                                                                                         join public.entities s on s.id = r.source_id
                                                                                                                                                                               join public.entities d on d.id = r.target_id
                                                                                                                                                                                     where (r.source_id = NEW.id or r.target_id = NEW.id)
                                                                                                                                                                                             and (r.campaign_id is distinct from s.campaign_id
                                                                                                                                                                                                       or s.campaign_id is distinct from d.campaign_id)
                                                                                                                                                                                                           ) or exists (
                                                                                                                                                                                                                 select 1 from public.entity_tags et
                                                                                                                                                                                                                       join public.tags t on t.id = et.tag_id
                                                                                                                                                                                                                             join public.entities e on e.id = et.entity_id
                                                                                                                                                                                                                                   where et.entity_id = NEW.id
                                                                                                                                                                                                                                           and e.campaign_id is distinct from t.campaign_id
                                                                                                                                                                                                                                               ) into v_invalid;
                                                                                                                                                                                                                                                 elsif TG_TABLE_NAME = 'tags' then
                                                                                                                                                                                                                                                     select exists (
                                                                                                                                                                                                                                                           select 1 from public.entity_tags et
                                                                                                                                                                                                                                                                 join public.entities e on e.id = et.entity_id
                                                                                                                                                                                                                                                                       join public.tags t on t.id = et.tag_id
                                                                                                                                                                                                                                                                             where et.tag_id = NEW.id
                                                                                                                                                                                                                                                                                     and e.campaign_id is distinct from t.campaign_id
                                                                                                                                                                                                                                                                                         ) into v_invalid;
                                                                                                                                                                                                                                                                                           end if;
                                                                                                                                                                                                                                                                                             if v_invalid then
                                                                                                                                                                                                                                                                                                 raise exception 'Entity relations and tags must stay within one campaign'
                                                                                                                                                                                                                                                                                                       using errcode = '23514';
                                                                                                                                                                                                                                                                                                         end if;
                                                                                                                                                                                                                                                                                                           return null;
                                                                                                                                                                                                                                                                                                           end;
                                                                                                                                                                                                                                                                                                           $function$;

CREATE OR REPLACE FUNCTION public.broadcast_fog_changes()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'pg_catalog'
  AS $function$
begin
  perform realtime.broadcast_changes(
    'fog:' || coalesce(new.scene_id, old.scene_id)::text,
    TG_OP,
    TG_OP,
    TG_TABLE_NAME,
    TG_TABLE_SCHEMA,
    NEW,
    OLD
  );
  return coalesce(new, old);
end;
$function$;

CREATE OR REPLACE FUNCTION public.broadcast_handout_changes()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'pg_catalog'
  AS $function$
declare
  topic_name text;
begin
  topic_name := 'handouts-visible:' || coalesce(new.campaign_id, old.campaign_id)::text;

  if tg_op = 'INSERT' then
    if new.is_visible then
      perform realtime.send(
        jsonb_build_object('record', jsonb_build_object(
          'id', new.id,
          'campaign_id', new.campaign_id,
          'name', new.name,
          'is_visible', true
        )), 'INSERT', topic_name, true
      );
    end if;
    return new;
  elsif tg_op = 'UPDATE' then
    if old.is_visible and not new.is_visible then
      perform realtime.send(
        jsonb_build_object('old_record', jsonb_build_object('id', old.id)),
        'DELETE', topic_name, true
      );
    elsif new.is_visible then
      perform realtime.send(
        jsonb_build_object('record', jsonb_build_object(
          'id', new.id,
          'campaign_id', new.campaign_id,
          'name', new.name,
          'is_visible', true
        )), case when old.is_visible then 'UPDATE' else 'INSERT' end,
        topic_name, true
      );
    end if;
    return new;
  elsif tg_op = 'DELETE' then
    if old.is_visible then
      perform realtime.send(
        jsonb_build_object('old_record', jsonb_build_object('id', old.id)),
        'DELETE', topic_name, true
      );
    end if;
    return old;
  end if;

  return coalesce(new, old);
end;
$function$;

CREATE OR REPLACE FUNCTION public.broadcast_message_changes()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'pg_catalog'
  AS $function$
begin
  perform realtime.broadcast_changes(
    'messages:' || coalesce(new.campaign_id, old.campaign_id)::text,
    TG_OP,
    TG_OP,
    TG_TABLE_NAME,
    TG_TABLE_SCHEMA,
    NEW,
    OLD
  );
  return coalesce(new, old);
end;
$function$;

CREATE OR REPLACE FUNCTION public.broadcast_music_state()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'pg_catalog'
  AS $function$
begin
  perform realtime.broadcast_changes(
    'music:' || coalesce(new.campaign_id, old.campaign_id)::text,
    TG_OP,
    TG_OP,
    TG_TABLE_NAME,
    TG_TABLE_SCHEMA,
    NEW,
    OLD
  );
  return coalesce(new, old);
end;
$function$;

CREATE OR REPLACE FUNCTION public.broadcast_scene_walls()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'pg_catalog'
  AS $function$
begin
  perform realtime.broadcast_changes(
    'walls:' || coalesce(new.campaign_id, old.campaign_id)::text,
    tg_op,
    tg_op,
    tg_table_name,
    tg_table_schema,
    new,
    old
  );
  return coalesce(new, old);
end;
$function$;

CREATE OR REPLACE FUNCTION public.broadcast_summon_requests()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'pg_catalog'
  AS $function$
begin
  perform realtime.broadcast_changes(
    'summons:' || coalesce(new.campaign_id, old.campaign_id)::text,
    tg_op,
    tg_op,
    tg_table_name,
    tg_table_schema,
    new,
    old
  );
  return coalesce(new, old);
end;
$function$;

CREATE OR REPLACE FUNCTION public.broadcast_token_changes()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'pg_catalog'
  AS $function$
begin
  perform realtime.broadcast_changes(
    'tokens:' || coalesce(new.scene_id, old.scene_id)::text,
    TG_OP,
    TG_OP,
    TG_TABLE_NAME,
    TG_TABLE_SCHEMA,
    NEW,
    OLD
  );
  return coalesce(new, old);
end;
$function$;

CREATE OR REPLACE FUNCTION public.broadcast_token_owners()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'pg_catalog'
  AS $function$
begin
  perform realtime.broadcast_changes(
    'token-owners:' || coalesce(new.campaign_id, old.campaign_id)::text,
    tg_op,
    tg_op,
    tg_table_name,
    tg_table_schema,
    new,
    old
  );
  return coalesce(new, old);
end;
$function$;

CREATE OR REPLACE FUNCTION public.count_entity_backlinks (
  p_campaign_id uuid
)
  RETURNS TABLE (
    entity_id       uuid,
    backlinks_count bigint
  )
  LANGUAGE plpgsql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public', 'pg_temp'
  AS $function$
declare
  v_is_dm boolean;
begin
  if auth.uid() is null or not exists (
    select 1 from public.campaign_members cm
    where cm.campaign_id = p_campaign_id and cm.user_id = auth.uid()
  ) then
    raise exception 'Not authorized to view backlink counts' using errcode = '42501';
  end if;

  v_is_dm := public.is_campaign_dm(p_campaign_id);

  return query
  select e.id, count(c.id)::bigint
  from public.entities e
  left join public.chapters c
    on c.campaign_id = e.campaign_id
    and c.content_md like '%[[' || e.name || ']]%'
    and (v_is_dm or c.is_visible_to_players = true)
  where e.campaign_id = p_campaign_id
    and (v_is_dm or e.is_visible_to_players = true)
  group by e.id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.find_entity_backlinks (
  p_entity_id uuid
)
  RETURNS TABLE (
    chapter_id         uuid,
    chapter_title      text,
    chapter_updated_at timestamp with time zone,
    snippets           text[]
  )
  LANGUAGE plpgsql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public', 'pg_temp'
  AS $function$
declare
  v_entity_name text;
  v_campaign_id uuid;
  v_is_dm boolean;
begin
  select e.name, e.campaign_id into v_entity_name, v_campaign_id
  from public.entities e
  where e.id = p_entity_id;

  if v_campaign_id is null or auth.uid() is null or not exists (
    select 1 from public.campaign_members cm
    where cm.campaign_id = v_campaign_id and cm.user_id = auth.uid()
  ) then
    raise exception 'Not authorized to view entity backlinks' using errcode = '42501';
  end if;

  v_is_dm := public.is_campaign_dm(v_campaign_id);
  if not v_is_dm and not exists (
    select 1 from public.entities e
    where e.id = p_entity_id and e.is_visible_to_players = true
  ) then
    raise exception 'Not authorized to view entity backlinks' using errcode = '42501';
  end if;

  return query
  with matched_chapters as (
    select c.id, c.title, c.updated_at, c.content_md
    from public.chapters c
    where c.campaign_id = v_campaign_id
      and c.content_md like '%[[' || v_entity_name || ']]%'
      and (v_is_dm or c.is_visible_to_players = true)
  )
  select
    mc.id,
    mc.title,
    mc.updated_at,
    (
      select array_agg(trim(substring(mc.content_md from greatest(1, position(']]' in substring(mc.content_md, m.match_pos + length(v_entity_name) + 4)) + m.match_pos - 80) for 200))) as snippet
      from (select position('[[' || v_entity_name || ']]' in mc.content_md) as match_pos) m
      where m.match_pos > 0 limit 1
    ) as snippets
  from matched_chapters mc
  order by mc.updated_at desc;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_campaign_stats (
  p_campaign_id uuid
)
  RETURNS jsonb
  LANGUAGE plpgsql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public', 'pg_temp'
  AS $function$
declare
  v_result jsonb;
begin
  if auth.uid() is null or not public.is_campaign_dm(p_campaign_id) then
    raise exception 'Not authorized to view campaign statistics' using errcode = '42501';
  end if;

  with chapters_stats as (
    select
      count(*) as total,
      count(*) filter (where is_visible_to_players) as visible,
      count(*) filter (where is_visible_to_players = false) as hidden,
      count(*) filter (where length(trim(content_md)) < 50) as empty
    from public.chapters where campaign_id = p_campaign_id
  ),
  entities_stats as (
    select
      count(*) as total,
      count(*) filter (where is_visible_to_players) as visible,
      count(*) filter (where length(trim(coalesce(description, ''))) = 0) as no_description,
      count(*) filter (where type = 'npc') as npc,
      count(*) filter (where type = 'location') as location,
      count(*) filter (where type = 'item') as item,
      count(*) filter (where type = 'monster') as monster,
      count(*) filter (where type = 'faction') as faction,
      count(*) filter (where type = 'quest') as quest,
      count(*) filter (where type = 'note') as note
    from public.entities where campaign_id = p_campaign_id
  ),
  entities_without_stats as (
    select count(*) as count
    from public.entities
    where campaign_id = p_campaign_id
      and type = 'monster'
      and (data_json->>'ac' is null or data_json->>'hp_max' is null)
  ),
  relations_stats as (
    select count(*) as total from public.entity_relations where campaign_id = p_campaign_id
  ),
  tags_stats as (
    select count(*) as total from public.tags where campaign_id = p_campaign_id
  ),
  recent_chapters as (
    select 'chapter' as type, id, title as name, updated_at
    from public.chapters where campaign_id = p_campaign_id
    order by updated_at desc limit 3
  ),
  recent_entities as (
    select 'entity' as type, id, name, updated_at
    from public.entities where campaign_id = p_campaign_id
    order by updated_at desc limit 3
  ),
  recent as (
    select * from recent_chapters
    union all
    select * from recent_entities
    order by updated_at desc limit 5
  )
  select jsonb_build_object(
    'chapters', (select row_to_json(chapters_stats) from chapters_stats),
    'entities', (select row_to_json(entities_stats) from entities_stats),
    'entities_without_stats', (select count from entities_without_stats),
    'relations', (select total from relations_stats),
    'tags', (select total from tags_stats),
    'recent', coalesce(
      (select jsonb_agg(
        jsonb_build_object('type', type, 'id', id, 'name', name, 'updated_at', updated_at)
        order by updated_at desc
      ) from recent),
      '[]'::jsonb
    )
  )
  into v_result;

  return v_result;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_campaign_tags (
  p_campaign_id uuid
)
  RETURNS TABLE (
    tag_id         uuid,
    tag_name       text,
    tag_color      text,
    entities_count bigint
  )
  LANGUAGE plpgsql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public', 'pg_temp'
  AS $function$
declare
  v_is_dm boolean;
begin
  if auth.uid() is null or not exists (
    select 1 from public.campaign_members cm
    where cm.campaign_id = p_campaign_id and cm.user_id = auth.uid()
  ) then
    raise exception 'Not authorized to view campaign tags' using errcode = '42501';
  end if;

  v_is_dm := public.is_campaign_dm(p_campaign_id);

  return query
  select t.id, t.name, t.color, count(distinct e.id)::bigint as entities_count
  from public.tags t
  left join public.entity_tags et on et.tag_id = t.id
  left join public.entities e
    on e.id = et.entity_id
    and e.campaign_id = p_campaign_id
    and (v_is_dm or e.is_visible_to_players = true)
  where t.campaign_id = p_campaign_id
    and (v_is_dm or e.id is not null)
  group by t.id, t.name, t.color
  order by t.name;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_chapter_entities (
  p_chapter_id uuid
)
  RETURNS TABLE (
    entity_id   uuid,
    entity_name text,
    entity_type text
  )
  LANGUAGE plpgsql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public', 'pg_temp'
  AS $function$
declare
  v_campaign_id uuid;
  v_content_md text;
  v_is_dm boolean;
  v_chapter_visible boolean;
begin
  select c.campaign_id, c.content_md, c.is_visible_to_players
  into v_campaign_id, v_content_md, v_chapter_visible
  from public.chapters c
  where c.id = p_chapter_id;

  if v_campaign_id is null or auth.uid() is null or not exists (
    select 1 from public.campaign_members cm
    where cm.campaign_id = v_campaign_id and cm.user_id = auth.uid()
  ) then
    raise exception 'Not authorized to view chapter entities' using errcode = '42501';
  end if;

  v_is_dm := public.is_campaign_dm(v_campaign_id);
  if not v_is_dm and v_chapter_visible is distinct from true then
    raise exception 'Not authorized to view chapter entities' using errcode = '42501';
  end if;

  return query
  select e.id, e.name, e.type::text
  from public.entities e
  where e.campaign_id = v_campaign_id
    and v_content_md like '%[[' || e.name || ']]%'
    and (v_is_dm or e.is_visible_to_players = true)
  order by e.name;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_entities_tags_map (
  p_campaign_id uuid
)
  RETURNS TABLE (
    entity_id uuid,
    tags      jsonb
  )
  LANGUAGE plpgsql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public', 'pg_temp'
  AS $function$
declare
  v_is_dm boolean;
begin
  if auth.uid() is null or not exists (
    select 1 from public.campaign_members cm
    where cm.campaign_id = p_campaign_id and cm.user_id = auth.uid()
  ) then
    raise exception 'Not authorized to view entity tags' using errcode = '42501';
  end if;

  v_is_dm := public.is_campaign_dm(p_campaign_id);

  return query
  select e.id,
    coalesce(
      jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'color', t.color) order by t.name)
        filter (where t.id is not null),
      '[]'::jsonb
    )
  from public.entities e
  left join public.entity_tags et on et.entity_id = e.id
  left join public.tags t on t.id = et.tag_id and t.campaign_id = p_campaign_id
  where e.campaign_id = p_campaign_id
    and (v_is_dm or e.is_visible_to_players = true)
  group by e.id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_entity_relations (
  p_entity_id uuid
)
  RETURNS TABLE (
    relation_id   uuid,
    direction     text,
    relation_type text,
    source_id     uuid,
    source_name   text,
    source_type   text,
    target_id     uuid,
    target_name   text,
    target_type   text,
    metadata      jsonb
  )
  LANGUAGE plpgsql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public', 'pg_temp'
  AS $function$
declare
  v_campaign_id uuid;
  v_is_dm boolean;
begin
  select e.campaign_id into v_campaign_id
  from public.entities e where e.id = p_entity_id;

  if v_campaign_id is null or auth.uid() is null or not exists (
    select 1 from public.campaign_members cm
    where cm.campaign_id = v_campaign_id and cm.user_id = auth.uid()
  ) then
    raise exception 'Not authorized to view entity relations' using errcode = '42501';
  end if;

  v_is_dm := public.is_campaign_dm(v_campaign_id);
  if not v_is_dm and not exists (
    select 1 from public.entities e
    where e.id = p_entity_id and e.is_visible_to_players = true
  ) then
    raise exception 'Not authorized to view entity relations' using errcode = '42501';
  end if;

  return query
  select r.id, 'outgoing'::text, r.relation_type::text,
    s.id, s.name, s.type::text, t.id, t.name, t.type::text, r.metadata
  from public.entity_relations r
  join public.entities s on s.id = r.source_id and s.campaign_id = v_campaign_id
  join public.entities t on t.id = r.target_id and t.campaign_id = v_campaign_id
  where r.source_id = p_entity_id and r.campaign_id = v_campaign_id
    and (v_is_dm or (s.is_visible_to_players = true and t.is_visible_to_players = true))
  union all
  select r.id, 'incoming'::text, r.relation_type::text,
    s.id, s.name, s.type::text, t.id, t.name, t.type::text, r.metadata
  from public.entity_relations r
  join public.entities s on s.id = r.source_id and s.campaign_id = v_campaign_id
  join public.entities t on t.id = r.target_id and t.campaign_id = v_campaign_id
  where r.target_id = p_entity_id and r.campaign_id = v_campaign_id
    and (v_is_dm or (s.is_visible_to_players = true and t.is_visible_to_players = true));
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_entity_tags (
  p_entity_id uuid
)
  RETURNS TABLE (
    tag_id     uuid,
    tag_name   text,
    tag_color  text,
    created_at timestamp with time zone
  )
  LANGUAGE plpgsql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public', 'pg_temp'
  AS $function$
declare
  v_campaign_id uuid;
  v_is_dm boolean;
begin
  select e.campaign_id into v_campaign_id
  from public.entities e where e.id = p_entity_id;

  if v_campaign_id is null or auth.uid() is null or not exists (
    select 1 from public.campaign_members cm
    where cm.campaign_id = v_campaign_id and cm.user_id = auth.uid()
  ) then
    raise exception 'Not authorized to view entity tags' using errcode = '42501';
  end if;

  v_is_dm := public.is_campaign_dm(v_campaign_id);
  if not v_is_dm and not exists (
    select 1 from public.entities e
    where e.id = p_entity_id and e.is_visible_to_players = true
  ) then
    raise exception 'Not authorized to view entity tags' using errcode = '42501';
  end if;

  return query
  select t.id, t.name, t.color, et.created_at
  from public.entity_tags et
  join public.tags t on t.id = et.tag_id and t.campaign_id = v_campaign_id
  where et.entity_id = p_entity_id
  order by t.name;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_location_descendants (
  p_root_id uuid
)
  RETURNS TABLE (
    relation_id uuid,
    entity_id   uuid,
    entity_name text,
    depth       integer
  )
  LANGUAGE plpgsql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public', 'pg_temp'
  AS $function$
declare
  v_campaign_id uuid;
  v_is_dm boolean;
begin
  select e.campaign_id into v_campaign_id
  from public.entities e
  where e.id = p_root_id;

  if v_campaign_id is null or auth.uid() is null or not exists (
    select 1 from public.campaign_members cm
    where cm.campaign_id = v_campaign_id and cm.user_id = auth.uid()
  ) then
    raise exception 'Not authorized to view location descendants' using errcode = '42501';
  end if;

  v_is_dm := public.is_campaign_dm(v_campaign_id);
  if not v_is_dm and not exists (
    select 1 from public.entities e
    where e.id = p_root_id and e.is_visible_to_players = true
  ) then
    raise exception 'Not authorized to view location descendants' using errcode = '42501';
  end if;

  return query
  with recursive tree as (
    select r.id as relation_id, e.id as entity_id, e.name as entity_name, 1 as depth
    from public.entity_relations r
    join public.entities e on e.id = r.target_id
    where r.source_id = p_root_id
      and r.relation_type = 'parent_of'
      and r.campaign_id = v_campaign_id
      and e.campaign_id = v_campaign_id
      and (v_is_dm or e.is_visible_to_players = true)
    union all
    select r.id, e.id, e.name, t.depth + 1
    from public.entity_relations r
    join public.entities e on e.id = r.target_id
    join tree t on t.entity_id = r.source_id
    where r.relation_type = 'parent_of'
      and r.campaign_id = v_campaign_id
      and e.campaign_id = v_campaign_id
      and t.depth < 10
      and (v_is_dm or e.is_visible_to_players = true)
  )
  select tree.relation_id, tree.entity_id, tree.entity_name, tree.depth
  from tree
  order by tree.depth, tree.entity_name;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_location_path (
  p_entity_id uuid
)
  RETURNS TABLE (
    entity_id   uuid,
    entity_name text,
    entity_type text,
    entity_icon text,
    depth       integer
  )
  LANGUAGE plpgsql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public', 'pg_temp'
  AS $function$
declare
  v_campaign_id uuid;
  v_is_dm boolean;
begin
  select e.campaign_id into v_campaign_id
  from public.entities e
  where e.id = p_entity_id;

  if v_campaign_id is null or auth.uid() is null or not exists (
    select 1 from public.campaign_members cm
    where cm.campaign_id = v_campaign_id and cm.user_id = auth.uid()
  ) then
    raise exception 'Not authorized to view location path' using errcode = '42501';
  end if;

  v_is_dm := public.is_campaign_dm(v_campaign_id);
  if not v_is_dm and not exists (
    select 1 from public.entities e
    where e.id = p_entity_id and e.is_visible_to_players = true
  ) then
    raise exception 'Not authorized to view location path' using errcode = '42501';
  end if;

  return query
  with recursive path as (
    select e.id as entity_id, e.name as entity_name, e.type::text as entity_type,
      1 as depth, e.id as next_id
    from public.entities e
    where e.id = p_entity_id and e.campaign_id = v_campaign_id
      and (v_is_dm or e.is_visible_to_players = true)
    union all
    select e.id, e.name, e.type::text, p.depth + 1, e.id
    from public.entity_relations r
    join public.entities e on e.id = r.target_id
    join path p on p.next_id = r.source_id
    where r.relation_type in ('located_in', 'parent_of')
      and r.campaign_id = v_campaign_id
      and e.campaign_id = v_campaign_id
      and p.depth < 10
      and (v_is_dm or e.is_visible_to_players = true)
  )
  select path.entity_id, path.entity_name, path.entity_type, null::text, path.depth
  from path
  order by path.depth desc;
end;
$function$;

CREATE OR REPLACE FUNCTION public.handle_new_campaign()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SECURITY DEFINER
  AS $function$
begin
  insert into public.campaign_members (campaign_id, user_id, role)
  values (new.id, new.owner_id, 'dm');
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.handle_new_user_settings()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SECURITY DEFINER
  AS $function$
begin
  insert into public.user_settings (user_id)
  values (new.id)
  on conflict (user_id) do nothing;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.handle_new_user()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SECURITY DEFINER
  AS $function$
begin
  insert into public.profiles (id, username, display_name)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'username', split_part(new.email, '@', 1)),
    coalesce(new.raw_user_meta_data->>'display_name', split_part(new.email, '@', 1))
  );
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.is_campaign_dm (
  campaign_id uuid
)
  RETURNS boolean
  LANGUAGE sql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
  select exists (
    select 1 from public.campaigns
    where id = campaign_id
      and owner_id = auth.uid()
  );
$function$;

CREATE OR REPLACE FUNCTION public.join_campaign_by_code (
  code text
)
  RETURNS uuid
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'pg_temp'
  AS $function$
declare
  v_campaign_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  if code is null or length(trim(code)) = 0 or length(code) > 256 then
    raise exception 'Invalid invite code' using errcode = '22023';
  end if;

  select c.id into v_campaign_id
  from public.campaigns c
  where c.invite_code = code;

  if v_campaign_id is null then
    raise exception 'Invalid invite code' using errcode = '22023';
  end if;

  insert into public.campaign_members (campaign_id, user_id, role)
  values (v_campaign_id, auth.uid(), 'player')
  on conflict (campaign_id, user_id) do nothing;

  return v_campaign_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_relation_campaign()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SECURITY DEFINER
  AS $function$
begin
  select campaign_id into new.campaign_id
  from public.entities
  where id = new.source_id;

  if new.campaign_id is null then
    raise exception 'Source entity not found';
  end if;

  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_updated_at()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  AS $function$
begin
  new.updated_at = now();
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.update_character_data_cas (
  p_character_id uuid,
  p_campaign_id  uuid,
  p_expected     jsonb,
  p_next         jsonb
)
  RETURNS boolean
  LANGUAGE plpgsql
  SET search_path TO ''
  AS $function$
begin
 if (select auth.uid()) is null then return false; end if;
 if p_expected is null or p_next is null or jsonb_typeof(p_expected)<>'object' or jsonb_typeof(p_next)<>'object' or length(p_next::text)>200000 then
  raise exception 'Invalid character data' using errcode='22023';
 end if;
 update public.characters set data_json=p_next where id=p_character_id and campaign_id=p_campaign_id and data_json=p_expected;
 return found;
end;
$function$;

CREATE OR REPLACE FUNCTION public.update_character_identity_atomic (
  p_character_id uuid,
  p_campaign_id  uuid,
  p_class        text,
  p_subclass     text DEFAULT NULL::text
)
  RETURNS boolean
  LANGUAGE plpgsql
  SET search_path TO ''
  AS $function$
declare
  v_class text;
  v_expected text;
begin
  if (select auth.uid()) is null then return false; end if;
  v_class := regexp_replace(p_class, '^srd-2024_', '');
  if v_class is null or v_class not in ('barbarian','bard','cleric','druid','fighter','monk','paladin','ranger','rogue','sorcerer','warlock','wizard') then
    raise exception 'Invalid base class' using errcode = '22023';
  end if;
  if p_subclass is not null then
    v_expected := case p_subclass
      when 'srd-2024_path-of-the-berserker' then 'barbarian'
      when 'srd-2024_college-of-lore' then 'bard'
      when 'srd-2024_life-domain' then 'cleric'
      when 'srd-2024_circle-of-the-land' then 'druid'
      when 'srd-2024_champion' then 'fighter'
      when 'srd-2024_warrior-of-the-open-hand' then 'monk'
      when 'srd-2024_oath-of-devotion' then 'paladin'
      when 'srd-2024_hunter' then 'ranger'
      when 'srd-2024_thief' then 'rogue'
      when 'srd-2024_draconic-sorcery' then 'sorcerer'
      when 'srd-2024_fiend-patron' then 'warlock'
      when 'srd-2024_evoker' then 'wizard'
      else null end;
    if v_expected is distinct from v_class then
      raise exception 'Subclass does not match base class' using errcode = '22023';
    end if;
  end if;
  update public.characters
  set data_json = case when p_subclass is null
    then jsonb_set(coalesce(data_json, '{}'::jsonb) - 'subclass', '{class}', to_jsonb(v_class), true)
    else jsonb_set(jsonb_set(coalesce(data_json, '{}'::jsonb), '{class}', to_jsonb(v_class), true), '{subclass}', to_jsonb(p_subclass), true)
    end
  where id = p_character_id and campaign_id = p_campaign_id;
  return found;
end;
$function$;

CREATE OR REPLACE FUNCTION public.user_campaign_ids()
  RETURNS SETOF uuid
  LANGUAGE sql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
  select campaign_id from public.campaign_members where user_id = auth.uid();
$function$;

CREATE OR REPLACE FUNCTION public.user_dm_campaign_ids()
  RETURNS SETOF uuid
  LANGUAGE sql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
  select id from public.campaigns where owner_id = auth.uid();
$function$;

ALTER TABLE public.campaign_members ADD CONSTRAINT campaign_members_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE public.campaign_members ADD CONSTRAINT campaign_members_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles (id) ON DELETE CASCADE;

ALTER TABLE "public"."campaign_members"
  ENABLE ROW LEVEL SECURITY;

ALTER TABLE "public"."campaign_members"
  ADD COLUMN "role" public.campaign_role NOT NULL DEFAULT 'player'::public.campaign_role;

ALTER TABLE "public"."campaign_members"
  ADD COLUMN "joined_at" timestamp WITH time zone DEFAULT now();

CREATE INDEX idx_campaign_members_campaign_id ON public.campaign_members USING btree (campaign_id);

CREATE INDEX idx_campaign_members_user_id ON public.campaign_members USING btree (user_id);

ALTER TABLE "public"."campaigns_genre_backup"
  ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.campaigns ADD CONSTRAINT campaigns_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.profiles (id) ON DELETE CASCADE;

ALTER TABLE "public"."campaigns"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX idx_campaigns_owner_id ON public.campaigns USING btree (owner_id);

CREATE INDEX idx_campaigns_updated_at ON public.campaigns USING btree (updated_at DESC);

ALTER TABLE public.chapters ADD CONSTRAINT chapters_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE "public"."chapters"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX chapters_campaign_id_idx ON public.chapters USING btree (campaign_id);

CREATE INDEX chapters_order_idx ON public.chapters USING btree (campaign_id, order_index);

CREATE INDEX idx_chapters_campaign_id ON public.chapters USING btree (campaign_id);

CREATE INDEX idx_chapters_order_index ON public.chapters USING btree (campaign_id, order_index);

ALTER TABLE public.characters ADD CONSTRAINT characters_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE public.characters ADD CONSTRAINT characters_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles (id) ON DELETE CASCADE;

ALTER TABLE "public"."characters"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX characters_active_idx ON public.characters USING btree (campaign_id, is_active);

CREATE INDEX characters_campaign_idx ON public.characters USING btree (campaign_id);

CREATE INDEX characters_user_idx ON public.characters USING btree (user_id);

CREATE INDEX idx_characters_campaign_id ON public.characters USING btree (campaign_id);

CREATE INDEX idx_characters_user_id ON public.characters USING btree (user_id);

ALTER TABLE public.entities ADD CONSTRAINT entities_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE "public"."entities"
  ENABLE ROW LEVEL SECURITY;

ALTER TABLE "public"."entities"
  ADD COLUMN "type" public.entity_type NOT NULL;

ALTER TABLE "public"."entities"
  ADD COLUMN "name" text NOT NULL;

ALTER TABLE "public"."entities"
  ADD COLUMN "description" text DEFAULT ''::text;

ALTER TABLE "public"."entities"
  ADD COLUMN "data_json" jsonb DEFAULT '{}'::jsonb;

ALTER TABLE "public"."entities"
  ADD COLUMN "image_url" text;

ALTER TABLE "public"."entities"
  ADD COLUMN "is_visible_to_players" boolean NOT NULL DEFAULT false;

ALTER TABLE "public"."entities"
  ADD COLUMN "created_at" timestamp WITH time zone DEFAULT now();

ALTER TABLE "public"."entities"
  ADD COLUMN "updated_at" timestamp WITH time zone DEFAULT now();

CREATE INDEX entities_name_idx ON public.entities USING btree (campaign_id, name);

CREATE INDEX idx_entities_campaign_id ON public.entities USING btree (campaign_id);

CREATE INDEX idx_entities_type ON public.entities USING btree (campaign_id, TYPE);

CREATE INDEX idx_entities_updated_at ON public.entities USING btree (campaign_id, updated_at DESC);

ALTER TABLE public.entity_relations ADD CONSTRAINT entity_relations_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE public.entity_relations ADD CONSTRAINT entity_relations_source_id_fkey FOREIGN KEY (source_id) REFERENCES public.entities (id) ON DELETE CASCADE;

ALTER TABLE public.entity_relations ADD CONSTRAINT entity_relations_target_id_fkey FOREIGN KEY (target_id) REFERENCES public.entities (id) ON DELETE CASCADE;

ALTER TABLE "public"."entity_relations"
  ENABLE ROW LEVEL SECURITY;

ALTER TABLE "public"."entity_relations"
  ADD COLUMN "relation_type" public.relation_type NOT NULL;

ALTER TABLE "public"."entity_relations"
  ADD COLUMN "metadata" jsonb DEFAULT '{}'::jsonb;

ALTER TABLE "public"."entity_relations"
  ADD COLUMN "created_at" timestamp WITH time zone DEFAULT now();

ALTER TABLE "public"."entity_relations"
  ADD CONSTRAINT "unique_relation" UNIQUE (source_id, target_id, relation_type);

CREATE INDEX entity_relations_campaign_idx ON public.entity_relations USING btree (campaign_id);

CREATE INDEX entity_relations_source_idx ON public.entity_relations USING btree (source_id);

CREATE INDEX entity_relations_target_idx ON public.entity_relations USING btree (target_id);

CREATE INDEX entity_relations_type_idx ON public.entity_relations USING btree (relation_type);

CREATE INDEX idx_entity_relations_source ON public.entity_relations USING btree (source_id);

CREATE INDEX idx_entity_relations_target ON public.entity_relations USING btree (target_id);

ALTER TABLE public.entity_tags ADD CONSTRAINT entity_tags_entity_id_fkey FOREIGN KEY (entity_id) REFERENCES public.entities (id) ON DELETE CASCADE;

ALTER TABLE public.entity_tags ADD CONSTRAINT entity_tags_tag_id_fkey FOREIGN KEY (tag_id) REFERENCES public.tags (id) ON DELETE CASCADE;

ALTER TABLE "public"."entity_tags"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX entity_tags_entity_idx ON public.entity_tags USING btree (entity_id);

CREATE INDEX entity_tags_tag_idx ON public.entity_tags USING btree (tag_id);

ALTER TABLE public.entity_templates ADD CONSTRAINT entity_templates_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE "public"."entity_templates"
  ENABLE ROW LEVEL SECURITY;

ALTER TABLE "public"."entity_templates"
  ADD COLUMN "type" public.entity_type NOT NULL;

ALTER TABLE "public"."entity_templates"
  ADD COLUMN "name" text NOT NULL;

ALTER TABLE "public"."entity_templates"
  ADD COLUMN "description" text DEFAULT ''::text;

ALTER TABLE "public"."entity_templates"
  ADD COLUMN "data_json" jsonb DEFAULT '{}'::jsonb;

ALTER TABLE "public"."entity_templates"
  ADD COLUMN "icon" text;

ALTER TABLE "public"."entity_templates"
  ADD COLUMN "is_builtin" boolean NOT NULL DEFAULT false;

ALTER TABLE "public"."entity_templates"
  ADD COLUMN "created_at" timestamp WITH time zone NOT NULL DEFAULT now();

ALTER TABLE "public"."entity_templates"
  ADD CONSTRAINT "template_name_max_length" CHECK ((length(name) <= 100));

ALTER TABLE "public"."entity_templates"
  ADD CONSTRAINT "template_name_not_empty" CHECK ((length(TRIM(BOTH FROM name)) > 0));

CREATE INDEX entity_templates_campaign_idx ON public.entity_templates USING btree (campaign_id);

CREATE INDEX entity_templates_type_idx ON public.entity_templates USING btree (campaign_id, TYPE);

ALTER TABLE public.fog_areas ADD CONSTRAINT fog_areas_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE public.fog_areas ADD CONSTRAINT fog_areas_scene_id_fkey FOREIGN KEY (scene_id) REFERENCES public.scenes (id) ON DELETE CASCADE;

ALTER TABLE "public"."fog_areas"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX fog_areas_scene_idx ON public.fog_areas USING btree (scene_id);

ALTER TABLE public.handouts ADD CONSTRAINT handouts_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE "public"."handouts"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX handouts_campaign_idx ON public.handouts USING btree (campaign_id);

CREATE INDEX idx_handouts_campaign_id ON public.handouts USING btree (campaign_id);

ALTER TABLE public.initiative ADD CONSTRAINT initiative_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE public.initiative ADD CONSTRAINT initiative_scene_id_fkey FOREIGN KEY (scene_id) REFERENCES public.scenes (id) ON DELETE CASCADE;

ALTER TABLE public.initiative ADD CONSTRAINT initiative_token_id_fkey FOREIGN KEY (token_id) REFERENCES public.tokens (id) ON DELETE CASCADE;

ALTER TABLE "public"."initiative"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX idx_initiative_scene_id ON public.initiative USING btree (scene_id);

CREATE INDEX initiative_campaign_idx ON public.initiative USING btree (campaign_id);

CREATE INDEX initiative_scene_idx ON public.initiative USING btree (scene_id, turn_order);

ALTER TABLE public.messages ADD CONSTRAINT messages_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE public.messages ADD CONSTRAINT messages_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles (id) ON DELETE CASCADE;

ALTER TABLE "public"."messages"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX idx_messages_campaign_id ON public.messages USING btree (campaign_id, created_at DESC);

CREATE INDEX messages_campaign_idx ON public.messages USING btree (campaign_id, created_at DESC);

CREATE INDEX messages_user_idx ON public.messages USING btree (user_id);

ALTER TABLE public.music_player_state ADD CONSTRAINT music_player_state_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE public.music_player_state ADD CONSTRAINT music_player_state_current_track_id_fkey FOREIGN KEY (current_track_id) REFERENCES public.tracks (id) ON DELETE SET NULL;

ALTER TABLE "public"."music_player_state"
  ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.playlists ADD CONSTRAINT playlists_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE "public"."playlists"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX playlists_campaign_idx ON public.playlists USING btree (campaign_id);

CREATE UNIQUE INDEX playlists_one_active_per_campaign ON public.playlists USING btree (campaign_id)
  WHERE (is_active = true);

ALTER TABLE public.profiles ADD CONSTRAINT profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users (id) ON DELETE CASCADE;

ALTER TABLE "public"."profiles"
  ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.scene_walls ADD CONSTRAINT scene_walls_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE public.scene_walls ADD CONSTRAINT scene_walls_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles (id) ON DELETE CASCADE;

ALTER TABLE public.scene_walls ADD CONSTRAINT scene_walls_scene_id_fkey FOREIGN KEY (scene_id) REFERENCES public.scenes (id) ON DELETE CASCADE;

ALTER TABLE "public"."scene_walls"
  ENABLE ROW LEVEL SECURITY;

ALTER TABLE "public"."scene_walls"
  REPLICA IDENTITY FULL;

CREATE INDEX idx_scene_walls_campaign_id ON public.scene_walls USING btree (campaign_id);

CREATE INDEX idx_scene_walls_scene_id ON public.scene_walls USING btree (scene_id);

ALTER TABLE public.scenes ADD CONSTRAINT scenes_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE "public"."scenes"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX idx_scenes_campaign_id ON public.scenes USING btree (campaign_id);

CREATE INDEX scenes_active_idx ON public.scenes USING btree (campaign_id, is_active);

CREATE INDEX scenes_campaign_idx ON public.scenes USING btree (campaign_id);

CREATE UNIQUE INDEX scenes_one_active_per_campaign ON public.scenes USING btree (campaign_id)
  WHERE (is_active = true);

ALTER TABLE public.session_logs ADD CONSTRAINT session_logs_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES public.profiles (id) ON DELETE SET NULL;

ALTER TABLE public.session_logs ADD CONSTRAINT session_logs_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE "public"."session_logs"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX idx_session_logs_campaign_id ON public.session_logs USING btree (campaign_id, created_at DESC);

CREATE INDEX session_logs_campaign_idx ON public.session_logs USING btree (campaign_id, created_at DESC);

ALTER TABLE public.session_recaps ADD CONSTRAINT session_recaps_session_id_fkey FOREIGN KEY (session_id) REFERENCES public.sessions (id) ON DELETE CASCADE;

ALTER TABLE "public"."session_recaps"
  ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.session_rsvp ADD CONSTRAINT session_rsvp_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles (id) ON DELETE CASCADE;

ALTER TABLE public.session_rsvp ADD CONSTRAINT session_rsvp_session_id_fkey FOREIGN KEY (session_id) REFERENCES public.sessions (id) ON DELETE CASCADE;

ALTER TABLE "public"."session_rsvp"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX idx_session_rsvp_session_id ON public.session_rsvp USING btree (session_id);

CREATE INDEX idx_session_rsvp_user_id ON public.session_rsvp USING btree (user_id);

ALTER TABLE public.sessions ADD CONSTRAINT sessions_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE public.sessions ADD CONSTRAINT sessions_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles (id) ON DELETE CASCADE;

ALTER TABLE "public"."sessions"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX idx_sessions_campaign_id ON public.sessions USING btree (campaign_id);

CREATE INDEX idx_sessions_starts_at ON public.sessions USING btree (campaign_id, starts_at);

ALTER TABLE "public"."srd_backgrounds"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX srd_backgrounds_name_idx ON public.srd_backgrounds USING btree (lower(name));

ALTER TABLE "public"."srd_classes"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX srd_classes_name_idx ON public.srd_classes USING btree (lower(name));

ALTER TABLE "public"."srd_items"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX srd_items_name_idx ON public.srd_items USING btree (lower(name));

ALTER TABLE "public"."srd_monsters"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX srd_monsters_name_idx ON public.srd_monsters USING btree (lower(name));

ALTER TABLE "public"."srd_species"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX srd_species_name_idx ON public.srd_species USING btree (lower(name));

ALTER TABLE "public"."srd_spells"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX srd_spells_name_idx ON public.srd_spells USING btree (lower(name));

ALTER TABLE public.summon_requests ADD CONSTRAINT summon_requests_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE public.summon_requests ADD CONSTRAINT summon_requests_monster_entity_id_fkey FOREIGN KEY (monster_entity_id) REFERENCES public.entities (id) ON DELETE SET NULL;

ALTER TABLE public.summon_requests ADD CONSTRAINT summon_requests_requester_id_fkey FOREIGN KEY (requester_id) REFERENCES public.profiles (id) ON DELETE CASCADE;

ALTER TABLE public.summon_requests ADD CONSTRAINT summon_requests_resolved_by_fkey FOREIGN KEY (resolved_by) REFERENCES public.profiles (id) ON DELETE SET NULL;

ALTER TABLE public.summon_requests ADD CONSTRAINT summon_requests_scene_id_fkey FOREIGN KEY (scene_id) REFERENCES public.scenes (id) ON DELETE CASCADE;

ALTER TABLE "public"."summon_requests"
  ENABLE ROW LEVEL SECURITY;

ALTER TABLE "public"."summon_requests"
  REPLICA IDENTITY FULL;

CREATE INDEX idx_summon_requests_campaign_id ON public.summon_requests USING btree (campaign_id);

CREATE INDEX idx_summon_requests_scene_id ON public.summon_requests USING btree (scene_id);

CREATE INDEX idx_summon_requests_status ON public.summon_requests USING btree (status);

ALTER TABLE public.tags ADD CONSTRAINT tags_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE "public"."tags"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX tags_campaign_id_idx ON public.tags USING btree (campaign_id);

CREATE INDEX tags_name_idx ON public.tags USING btree (campaign_id, lower(name));

ALTER TABLE public.token_owners ADD CONSTRAINT token_owners_added_by_fkey FOREIGN KEY (added_by) REFERENCES public.profiles (id) ON DELETE CASCADE;

ALTER TABLE public.token_owners ADD CONSTRAINT token_owners_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE public.token_owners ADD CONSTRAINT token_owners_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles (id) ON DELETE CASCADE;

ALTER TABLE public.token_owners ADD CONSTRAINT token_owners_token_id_fkey FOREIGN KEY (token_id) REFERENCES public.tokens (id) ON DELETE CASCADE;

ALTER TABLE "public"."token_owners"
  ENABLE ROW LEVEL SECURITY;

ALTER TABLE "public"."token_owners"
  REPLICA IDENTITY FULL;

CREATE INDEX idx_token_owners_campaign_id ON public.token_owners USING btree (campaign_id);

CREATE INDEX idx_token_owners_user_id ON public.token_owners USING btree (user_id);

ALTER TABLE public.tokens ADD CONSTRAINT tokens_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE public.tokens ADD CONSTRAINT tokens_character_id_fkey FOREIGN KEY (character_id) REFERENCES public.characters (id) ON DELETE SET NULL;

ALTER TABLE public.tokens ADD CONSTRAINT tokens_entity_id_fkey FOREIGN KEY (entity_id) REFERENCES public.entities (id) ON DELETE SET NULL;

ALTER TABLE public.tokens ADD CONSTRAINT tokens_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.profiles (id) ON DELETE SET NULL;

ALTER TABLE public.tokens ADD CONSTRAINT tokens_scene_id_fkey FOREIGN KEY (scene_id) REFERENCES public.scenes (id) ON DELETE CASCADE;

ALTER TABLE "public"."tokens"
  ENABLE ROW LEVEL SECURITY;

ALTER TABLE "public"."tokens"
  REPLICA IDENTITY FULL;

CREATE INDEX idx_tokens_campaign_id ON public.tokens USING btree (campaign_id);

CREATE INDEX idx_tokens_scene_id ON public.tokens USING btree (scene_id);

CREATE INDEX tokens_campaign_idx ON public.tokens USING btree (campaign_id);

CREATE INDEX tokens_owner_idx ON public.tokens USING btree (owner_id);

CREATE INDEX tokens_scene_idx ON public.tokens USING btree (scene_id);

ALTER TABLE public.tracks ADD CONSTRAINT tracks_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns (id) ON DELETE CASCADE;

ALTER TABLE public.tracks ADD CONSTRAINT tracks_playlist_id_fkey FOREIGN KEY (playlist_id) REFERENCES public.playlists (id) ON DELETE CASCADE;

ALTER TABLE "public"."tracks"
  ENABLE ROW LEVEL SECURITY;

CREATE INDEX tracks_playlist_idx ON public.tracks USING btree (playlist_id);

ALTER TABLE public.user_settings ADD CONSTRAINT user_settings_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles (id) ON DELETE CASCADE;

ALTER TABLE "public"."user_settings"
  ENABLE ROW LEVEL SECURITY;

CREATE TRIGGER on_auth_user_created_settings
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_user_settings();

CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_user();

CREATE POLICY "DM can add members" ON "public"."campaign_members"
  FOR INSERT
  TO PUBLIC
  WITH CHECK (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM can remove members" ON "public"."campaign_members"
  FOR DELETE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM sees all members" ON "public"."campaign_members"
  FOR SELECT
  TO PUBLIC
  USING ((campaign_id IN ( SELECT campaigns.id
   FROM public.campaigns
  WHERE (campaigns.owner_id = auth.uid()))));

CREATE POLICY "Members see own memberships" ON "public"."campaign_members"
  FOR SELECT
  TO PUBLIC
  USING ((user_id = auth.uid()));

CREATE TRIGGER campaigns_updated_at
  BEFORE UPDATE ON public.campaigns
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER on_campaign_created
  AFTER INSERT ON public.campaigns
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_campaign();

CREATE POLICY "Anyone can create campaign" ON "public"."campaigns"
  FOR INSERT
  TO PUBLIC
  WITH CHECK ((auth.uid() = owner_id));

CREATE POLICY "Members see campaigns they belong to" ON "public"."campaigns"
  FOR SELECT
  TO PUBLIC
  USING ((id IN ( SELECT public.user_campaign_ids() AS user_campaign_ids)));

CREATE POLICY "Owners can delete own campaigns" ON "public"."campaigns"
  FOR DELETE
  TO PUBLIC
  USING ((auth.uid() = owner_id));

CREATE POLICY "Owners can update own campaigns" ON "public"."campaigns"
  FOR UPDATE
  TO PUBLIC
  USING ((auth.uid() = owner_id));

CREATE POLICY "Owners see own campaigns" ON "public"."campaigns"
  FOR SELECT
  TO PUBLIC
  USING ((auth.uid() = owner_id));

CREATE TRIGGER chapters_updated_at
  BEFORE UPDATE ON public.chapters
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE POLICY "DM can create chapters" ON "public"."chapters"
  FOR INSERT
  TO PUBLIC
  WITH CHECK (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM can delete chapters" ON "public"."chapters"
  FOR DELETE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM can update chapters" ON "public"."chapters"
  FOR UPDATE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM sees all chapters" ON "public"."chapters"
  FOR SELECT
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "Players see visible chapters" ON "public"."chapters"
  FOR SELECT
  TO PUBLIC
  USING (((is_visible_to_players = true) AND (campaign_id IN ( SELECT public.user_campaign_ids() AS user_campaign_ids))));

CREATE TRIGGER characters_updated_at
  BEFORE UPDATE ON public.characters
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE POLICY "DM deletes characters in campaign" ON "public"."characters"
  FOR DELETE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM sees all characters in campaign" ON "public"."characters"
  FOR SELECT
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM updates characters in campaign" ON "public"."characters"
  FOR UPDATE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "Party members see visible characters" ON "public"."characters"
  FOR SELECT
  TO PUBLIC
  USING (((is_visible_to_party = true) AND (campaign_id IN ( SELECT public.user_campaign_ids() AS user_campaign_ids))));

CREATE POLICY "Player creates own character" ON "public"."characters"
  FOR INSERT
  TO PUBLIC
  WITH CHECK (((user_id = auth.uid()) AND (campaign_id IN ( SELECT public.user_campaign_ids() AS user_campaign_ids))));

CREATE POLICY "Player deletes own character" ON "public"."characters"
  FOR DELETE
  TO PUBLIC
  USING ((user_id = auth.uid()));

CREATE POLICY "Player sees own character" ON "public"."characters"
  FOR SELECT
  TO PUBLIC
  USING ((user_id = auth.uid()));

CREATE POLICY "Player updates own character" ON "public"."characters"
  FOR UPDATE
  TO PUBLIC
  USING ((user_id = auth.uid()));

CREATE CONSTRAINT TRIGGER entities_links_integrity
  AFTER UPDATE OF campaign_id ON public.entities DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW
  EXECUTE FUNCTION public.assert_entity_link_integrity();

CREATE TRIGGER entities_updated_at
  BEFORE UPDATE ON public.entities
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE POLICY "DM can create entities" ON "public"."entities"
  FOR INSERT
  TO PUBLIC
  WITH CHECK (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM can delete entities" ON "public"."entities"
  FOR DELETE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM can update entities" ON "public"."entities"
  FOR UPDATE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM sees all entities" ON "public"."entities"
  FOR SELECT
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "Players see visible entities" ON "public"."entities"
  FOR SELECT
  TO PUBLIC
  USING (((is_visible_to_players = true) AND (campaign_id IN ( SELECT public.user_campaign_ids() AS user_campaign_ids))));

CREATE CONSTRAINT TRIGGER entity_relations_integrity
  AFTER INSERT OR UPDATE ON public.entity_relations DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW
  EXECUTE FUNCTION public.assert_entity_link_integrity();

CREATE TRIGGER on_relation_created
  BEFORE INSERT ON public.entity_relations
  FOR EACH ROW
  EXECUTE FUNCTION public.set_relation_campaign();

CREATE POLICY "DM can create relations" ON "public"."entity_relations"
  FOR INSERT
  TO PUBLIC
  WITH CHECK (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM can delete relations" ON "public"."entity_relations"
  FOR DELETE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM can update relations" ON "public"."entity_relations"
  FOR UPDATE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM sees all relations" ON "public"."entity_relations"
  FOR SELECT
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "Members see visible relations" ON "public"."entity_relations"
  FOR SELECT
  TO "authenticated"
  USING (((campaign_id IN ( SELECT public.user_campaign_ids() AS user_campaign_ids)) AND (EXISTS ( SELECT 1
   FROM (public.entities src
     JOIN public.entities dst ON ((dst.id = entity_relations.target_id)))
  WHERE
    ((src.id = entity_relations.source_id) AND (src.campaign_id = entity_relations.campaign_id) AND (dst.campaign_id = entity_relations.campaign_id) AND (src.is_visible_to_players
    = true) AND (dst.is_visible_to_players = true))))));

CREATE CONSTRAINT TRIGGER entity_tags_integrity
  AFTER INSERT OR UPDATE ON public.entity_tags DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW
  EXECUTE FUNCTION public.assert_entity_link_integrity();

CREATE POLICY "DM can create entity_tags" ON "public"."entity_tags"
  FOR INSERT
  TO PUBLIC
  WITH CHECK ((entity_id IN ( SELECT entities.id
   FROM public.entities
  WHERE public.is_campaign_dm(entities.campaign_id))));

CREATE POLICY "DM can delete entity_tags" ON "public"."entity_tags"
  FOR DELETE
  TO PUBLIC
  USING ((entity_id IN ( SELECT entities.id
   FROM public.entities
  WHERE public.is_campaign_dm(entities.campaign_id))));

CREATE POLICY "DM sees entity_tags" ON "public"."entity_tags"
  FOR SELECT
  TO PUBLIC
  USING ((entity_id IN ( SELECT entities.id
   FROM public.entities
  WHERE public.is_campaign_dm(entities.campaign_id))));

CREATE POLICY "Members see visible entity_tags" ON "public"."entity_tags"
  FOR SELECT
  TO "authenticated"
  USING ((EXISTS ( SELECT 1
   FROM public.entities e
  WHERE ((e.id = entity_tags.entity_id) AND (e.is_visible_to_players = true) AND (e.campaign_id IN ( SELECT public.user_campaign_ids() AS user_campaign_ids))))));

CREATE POLICY "Anyone can see builtin templates" ON "public"."entity_templates"
  FOR SELECT
  TO PUBLIC
  USING ((is_builtin = true));

CREATE POLICY "DM creates templates" ON "public"."entity_templates"
  FOR INSERT
  TO PUBLIC
  WITH CHECK (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM deletes own templates" ON "public"."entity_templates"
  FOR DELETE
  TO PUBLIC
  USING ((public.is_campaign_dm(campaign_id) AND (is_builtin = false)));

CREATE POLICY "DM sees campaign templates" ON "public"."entity_templates"
  FOR SELECT
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM updates own templates" ON "public"."entity_templates"
  FOR UPDATE
  TO PUBLIC
  USING ((public.is_campaign_dm(campaign_id) AND (is_builtin = false)));

CREATE TRIGGER fog_broadcast_trigger
  AFTER INSERT OR DELETE OR UPDATE ON public.fog_areas
  FOR EACH ROW
  EXECUTE FUNCTION public.broadcast_fog_changes();

CREATE POLICY "DM creates fog" ON "public"."fog_areas"
  FOR INSERT
  TO PUBLIC
  WITH CHECK ((campaign_id IN ( SELECT public.user_dm_campaign_ids() AS user_dm_campaign_ids)));

CREATE POLICY "DM deletes fog" ON "public"."fog_areas"
  FOR DELETE
  TO PUBLIC
  USING ((campaign_id IN ( SELECT public.user_dm_campaign_ids() AS user_dm_campaign_ids)));

CREATE POLICY "DM sees fog" ON "public"."fog_areas"
  FOR SELECT
  TO PUBLIC
  USING ((campaign_id IN ( SELECT public.user_dm_campaign_ids() AS user_dm_campaign_ids)));

CREATE POLICY "DM updates fog" ON "public"."fog_areas"
  FOR UPDATE
  TO PUBLIC
  USING ((campaign_id IN ( SELECT public.user_dm_campaign_ids() AS user_dm_campaign_ids)));

CREATE POLICY "Players see revealed fog" ON "public"."fog_areas"
  FOR SELECT
  TO PUBLIC
  USING (((is_revealed = true) AND (campaign_id IN ( SELECT public.user_campaign_ids() AS user_campaign_ids))));

CREATE TRIGGER handouts_broadcast_trigger
  AFTER INSERT OR DELETE OR UPDATE ON public.handouts
  FOR EACH ROW
  EXECUTE FUNCTION public.broadcast_handout_changes();

CREATE POLICY "DM creates handouts" ON "public"."handouts"
  FOR INSERT
  TO PUBLIC
  WITH CHECK ((campaign_id IN ( SELECT public.user_dm_campaign_ids() AS user_dm_campaign_ids)));

CREATE POLICY "DM deletes handouts" ON "public"."handouts"
  FOR DELETE
  TO PUBLIC
  USING ((campaign_id IN ( SELECT public.user_dm_campaign_ids() AS user_dm_campaign_ids)));

CREATE POLICY "DM updates handouts" ON "public"."handouts"
  FOR UPDATE
  TO PUBLIC
  USING ((campaign_id IN ( SELECT public.user_dm_campaign_ids() AS user_dm_campaign_ids)));

CREATE POLICY "Members see visible handouts" ON "public"."handouts"
  FOR SELECT
  TO PUBLIC
  USING
    (((campaign_id IN ( SELECT public.user_campaign_ids() AS user_campaign_ids)) AND ((is_visible = true) OR (campaign_id IN ( SELECT public.user_dm_campaign_ids() AS
    user_dm_campaign_ids)))));

CREATE POLICY "DM manages initiative" ON "public"."initiative"
  FOR ALL
  TO PUBLIC
  USING ((scene_id IN ( SELECT s.id
   FROM (public.scenes s
     JOIN public.campaigns c ON ((c.id = s.campaign_id)))
  WHERE (c.owner_id = auth.uid()))));

CREATE POLICY "Members see initiative" ON "public"."initiative"
  FOR SELECT
  TO PUBLIC
  USING ((campaign_id IN ( SELECT campaign_members.campaign_id
   FROM public.campaign_members
  WHERE (campaign_members.user_id = auth.uid()))));

CREATE POLICY "Player updates own initiative" ON "public"."initiative"
  FOR UPDATE
  TO PUBLIC
  USING ((token_id IN ( SELECT t.id
   FROM public.tokens t
  WHERE (t.owner_id = auth.uid()))));

CREATE TRIGGER messages_broadcast_trigger
  AFTER INSERT OR DELETE OR UPDATE ON public.messages
  FOR EACH ROW
  EXECUTE FUNCTION public.broadcast_message_changes();

CREATE POLICY "Authors delete own messages" ON "public"."messages"
  FOR DELETE
  TO PUBLIC
  USING ((user_id = auth.uid()));

CREATE POLICY "DM delete messages" ON "public"."messages"
  FOR DELETE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "Members see messages" ON "public"."messages"
  FOR SELECT
  TO PUBLIC
  USING ((campaign_id IN ( SELECT campaign_members.campaign_id
   FROM public.campaign_members
  WHERE (campaign_members.user_id = auth.uid()))));

CREATE POLICY "Members send messages" ON "public"."messages"
  FOR INSERT
  TO PUBLIC
  WITH CHECK (((user_id = auth.uid()) AND (campaign_id IN ( SELECT public.user_campaign_ids() AS user_campaign_ids))));

CREATE TRIGGER music_state_broadcast_trigger
  AFTER INSERT OR DELETE OR UPDATE ON public.music_player_state
  FOR EACH ROW
  EXECUTE FUNCTION public.broadcast_music_state();

CREATE POLICY "DM manages player state" ON "public"."music_player_state"
  FOR ALL
  TO PUBLIC
  USING ((campaign_id IN ( SELECT public.user_dm_campaign_ids() AS user_dm_campaign_ids)));

CREATE POLICY "Members see player state" ON "public"."music_player_state"
  FOR SELECT
  TO PUBLIC
  USING ((campaign_id IN ( SELECT public.user_campaign_ids() AS user_campaign_ids)));

CREATE TRIGGER playlists_updated_at
  BEFORE UPDATE ON public.playlists
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE POLICY "DM manages playlists" ON "public"."playlists"
  FOR ALL
  TO PUBLIC
  USING ((campaign_id IN ( SELECT public.user_dm_campaign_ids() AS user_dm_campaign_ids)));

CREATE POLICY "Members see playlists" ON "public"."playlists"
  FOR SELECT
  TO PUBLIC
  USING ((campaign_id IN ( SELECT public.user_campaign_ids() AS user_campaign_ids)));

CREATE POLICY "Profiles are viewable by everyone" ON "public"."profiles"
  FOR SELECT
  TO PUBLIC
  USING (true);

CREATE POLICY "Users can insert own profile" ON "public"."profiles"
  FOR INSERT
  TO PUBLIC
  WITH CHECK ((auth.uid() = id));

CREATE POLICY "Users can update own profile" ON "public"."profiles"
  FOR UPDATE
  TO PUBLIC
  USING ((auth.uid() = id));

CREATE TRIGGER scene_walls_broadcast
  AFTER INSERT OR DELETE OR UPDATE ON public.scene_walls
  FOR EACH ROW
  EXECUTE FUNCTION public.broadcast_scene_walls();

CREATE POLICY "scene_walls_delete_dm" ON "public"."scene_walls"
  FOR DELETE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "scene_walls_insert_dm" ON "public"."scene_walls"
  FOR INSERT
  TO PUBLIC
  WITH CHECK (public.is_campaign_dm(campaign_id));

CREATE POLICY "scene_walls_select_members" ON "public"."scene_walls"
  FOR SELECT
  TO PUBLIC
  USING ((EXISTS ( SELECT 1
   FROM public.campaign_members cm
  WHERE ((cm.campaign_id = scene_walls.campaign_id) AND (cm.user_id = auth.uid())))));

CREATE POLICY "scene_walls_update_dm" ON "public"."scene_walls"
  FOR UPDATE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE TRIGGER scenes_updated_at
  BEFORE UPDATE ON public.scenes
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE POLICY "DM creates scenes" ON "public"."scenes"
  FOR INSERT
  TO PUBLIC
  WITH CHECK (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM deletes scenes" ON "public"."scenes"
  FOR DELETE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM sees all scenes" ON "public"."scenes"
  FOR SELECT
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM updates scenes" ON "public"."scenes"
  FOR UPDATE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "Players see active scene" ON "public"."scenes"
  FOR SELECT
  TO PUBLIC
  USING ((((is_active = true) OR (is_active = false)) AND (campaign_id IN ( SELECT public.user_campaign_ids() AS user_campaign_ids))));

CREATE POLICY "DM can delete logs" ON "public"."session_logs"
  FOR DELETE
  TO PUBLIC
  USING ((campaign_id IN ( SELECT public.user_dm_campaign_ids() AS user_dm_campaign_ids)));

CREATE POLICY "Members create logs" ON "public"."session_logs"
  FOR INSERT
  TO PUBLIC
  WITH CHECK (((actor_id = auth.uid()) AND (campaign_id IN ( SELECT public.user_campaign_ids() AS user_campaign_ids))));

CREATE POLICY "Members see logs" ON "public"."session_logs"
  FOR SELECT
  TO PUBLIC
  USING ((campaign_id IN ( SELECT public.user_campaign_ids() AS user_campaign_ids)));

CREATE POLICY "Campaign can read published recaps and GM can read drafts" ON "public"."session_recaps"
  FOR SELECT
  TO "authenticated"
  USING ((EXISTS ( SELECT 1
   FROM public.sessions s
  WHERE
    ((s.id = session_recaps.session_id) AND (public.is_campaign_dm(s.campaign_id) OR (session_recaps.published AND (s.campaign_id IN ( SELECT public.user_campaign_ids() AS
    user_campaign_ids))))))));

CREATE POLICY "GM can create a recap for a finished session" ON "public"."session_recaps"
  FOR INSERT
  TO "authenticated"
  WITH CHECK ((EXISTS ( SELECT 1
   FROM public.sessions s
  WHERE
    ((s.id = session_recaps.session_id) AND public.is_campaign_dm(s.campaign_id) AND (s.duration_minutes > 0) AND ((s.starts_at + ((s.duration_minutes)::double precision *
    '00:01:00'::interval)) <= now())))));

CREATE POLICY "GM can edit a recap for a finished session" ON "public"."session_recaps"
  FOR UPDATE
  TO "authenticated"
  USING ((EXISTS ( SELECT 1
   FROM public.sessions s
  WHERE
    ((s.id = session_recaps.session_id) AND public.is_campaign_dm(s.campaign_id) AND (s.duration_minutes > 0) AND ((s.starts_at + ((s.duration_minutes)::double precision *
    '00:01:00'::interval)) <= now())))));

CREATE POLICY "Campaign members can view session RSVPs" ON "public"."session_rsvp"
  FOR SELECT
  TO "authenticated"
  USING ((EXISTS ( SELECT 1
   FROM (public.sessions s
     JOIN public.campaign_members cm ON ((cm.campaign_id = s.campaign_id)))
  WHERE ((s.id = session_rsvp.session_id) AND (cm.user_id = ( SELECT auth.uid() AS uid))))));

CREATE POLICY "Members can create own session RSVP" ON "public"."session_rsvp"
  FOR INSERT
  TO "authenticated"
  WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM (public.sessions s
     JOIN public.campaign_members cm ON ((cm.campaign_id = s.campaign_id)))
  WHERE ((s.id = session_rsvp.session_id) AND (cm.user_id = ( SELECT auth.uid() AS uid)))))));

CREATE POLICY "Members can delete own session RSVP" ON "public"."session_rsvp"
  FOR DELETE
  TO "authenticated"
  USING (((user_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM (public.sessions s
     JOIN public.campaign_members cm ON ((cm.campaign_id = s.campaign_id)))
  WHERE ((s.id = session_rsvp.session_id) AND (cm.user_id = ( SELECT auth.uid() AS uid)))))));

CREATE POLICY "Members can update own session RSVP" ON "public"."session_rsvp"
  FOR UPDATE
  TO "authenticated"
  USING (((user_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM (public.sessions s
     JOIN public.campaign_members cm ON ((cm.campaign_id = s.campaign_id)))
  WHERE ((s.id = session_rsvp.session_id) AND (cm.user_id = ( SELECT auth.uid() AS uid)))))))
  WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM (public.sessions s
     JOIN public.campaign_members cm ON ((cm.campaign_id = s.campaign_id)))
  WHERE ((s.id = session_rsvp.session_id) AND (cm.user_id = ( SELECT auth.uid() AS uid)))))));

CREATE POLICY "sessions_delete_dm" ON "public"."sessions"
  FOR DELETE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "sessions_insert_dm" ON "public"."sessions"
  FOR INSERT
  TO PUBLIC
  WITH CHECK (public.is_campaign_dm(campaign_id));

CREATE POLICY "sessions_select_member" ON "public"."sessions"
  FOR SELECT
  TO PUBLIC
  USING ((EXISTS ( SELECT 1
   FROM public.campaign_members cm
  WHERE ((cm.campaign_id = sessions.campaign_id) AND (cm.user_id = auth.uid())))));

CREATE POLICY "sessions_update_dm" ON "public"."sessions"
  FOR UPDATE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id))
  WITH CHECK (public.is_campaign_dm(campaign_id));

CREATE POLICY "Read srd_backgrounds" ON "public"."srd_backgrounds"
  FOR SELECT
  TO PUBLIC
  USING (true);

CREATE POLICY "Read srd_classes" ON "public"."srd_classes"
  FOR SELECT
  TO PUBLIC
  USING (true);

CREATE POLICY "Read srd_items" ON "public"."srd_items"
  FOR SELECT
  TO PUBLIC
  USING (true);

CREATE POLICY "Read srd_monsters" ON "public"."srd_monsters"
  FOR SELECT
  TO PUBLIC
  USING (true);

CREATE POLICY "Read srd_species" ON "public"."srd_species"
  FOR SELECT
  TO PUBLIC
  USING (true);

CREATE POLICY "Read srd_spells" ON "public"."srd_spells"
  FOR SELECT
  TO PUBLIC
  USING (true);

CREATE TRIGGER summon_requests_broadcast
  AFTER INSERT OR DELETE OR UPDATE ON public.summon_requests
  FOR EACH ROW
  EXECUTE FUNCTION public.broadcast_summon_requests();

CREATE POLICY "summon_requests_insert_member" ON "public"."summon_requests"
  FOR INSERT
  TO PUBLIC
  WITH CHECK (((requester_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM public.campaign_members cm
  WHERE ((cm.campaign_id = summon_requests.campaign_id) AND (cm.user_id = auth.uid()))))));

CREATE POLICY "summon_requests_select_members" ON "public"."summon_requests"
  FOR SELECT
  TO PUBLIC
  USING ((EXISTS ( SELECT 1
   FROM public.campaign_members cm
  WHERE ((cm.campaign_id = summon_requests.campaign_id) AND (cm.user_id = auth.uid())))));

CREATE POLICY "summon_requests_update_dm" ON "public"."summon_requests"
  FOR UPDATE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE CONSTRAINT TRIGGER tags_links_integrity
  AFTER UPDATE OF campaign_id ON public.tags DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW
  EXECUTE FUNCTION public.assert_entity_link_integrity();

CREATE POLICY "DM can create tags" ON "public"."tags"
  FOR INSERT
  TO PUBLIC
  WITH CHECK (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM can delete tags" ON "public"."tags"
  FOR DELETE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM can update tags" ON "public"."tags"
  FOR UPDATE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "DM sees all tags" ON "public"."tags"
  FOR SELECT
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "Members see tags" ON "public"."tags"
  FOR SELECT
  TO PUBLIC
  USING ((campaign_id IN ( SELECT public.user_campaign_ids() AS user_campaign_ids)));

CREATE TRIGGER token_owners_broadcast
  AFTER INSERT OR DELETE ON public.token_owners
  FOR EACH ROW
  EXECUTE FUNCTION public.broadcast_token_owners();

CREATE POLICY "token_owners_delete_dm" ON "public"."token_owners"
  FOR DELETE
  TO PUBLIC
  USING (public.is_campaign_dm(campaign_id));

CREATE POLICY "token_owners_insert_dm" ON "public"."token_owners"
  FOR INSERT
  TO PUBLIC
  WITH CHECK (public.is_campaign_dm(campaign_id));

CREATE POLICY "token_owners_select_members" ON "public"."token_owners"
  FOR SELECT
  TO PUBLIC
  USING ((EXISTS ( SELECT 1
   FROM public.campaign_members cm
  WHERE ((cm.campaign_id = token_owners.campaign_id) AND (cm.user_id = auth.uid())))));

CREATE TRIGGER tokens_broadcast_trigger
  AFTER INSERT OR DELETE OR UPDATE ON public.tokens
  FOR EACH ROW
  EXECUTE FUNCTION public.broadcast_token_changes();

CREATE TRIGGER tokens_updated_at
  BEFORE UPDATE ON public.tokens
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE POLICY "DM creates tokens" ON "public"."tokens"
  FOR INSERT
  TO PUBLIC
  WITH CHECK ((scene_id IN ( SELECT s.id
   FROM (public.scenes s
     JOIN public.campaigns c ON ((c.id = s.campaign_id)))
  WHERE (c.owner_id = auth.uid()))));

CREATE POLICY "DM updates tokens" ON "public"."tokens"
  FOR UPDATE
  TO PUBLIC
  USING ((campaign_id IN ( SELECT public.user_dm_campaign_ids() AS user_dm_campaign_ids)));

CREATE POLICY "Delete tokens" ON "public"."tokens"
  FOR DELETE
  TO PUBLIC
  USING (((owner_id = auth.uid()) OR (scene_id IN ( SELECT s.id
   FROM (public.scenes s
     JOIN public.campaigns c ON ((c.id = s.campaign_id)))
  WHERE (c.owner_id = auth.uid())))));

CREATE POLICY "Members see tokens" ON "public"."tokens"
  FOR SELECT
  TO PUBLIC
  USING ((campaign_id IN ( SELECT public.user_campaign_ids() AS user_campaign_ids)));

CREATE POLICY "Players update own tokens" ON "public"."tokens"
  FOR UPDATE
  TO PUBLIC
  USING ((owner_id = auth.uid()));

CREATE POLICY "DM manages tracks" ON "public"."tracks"
  FOR ALL
  TO PUBLIC
  USING ((campaign_id IN ( SELECT public.user_dm_campaign_ids() AS user_dm_campaign_ids)));

CREATE POLICY "Members see tracks" ON "public"."tracks"
  FOR SELECT
  TO PUBLIC
  USING ((campaign_id IN ( SELECT public.user_campaign_ids() AS user_campaign_ids)));

CREATE TRIGGER user_settings_updated_at
  BEFORE UPDATE ON public.user_settings
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE POLICY "Users create own settings" ON "public"."user_settings"
  FOR INSERT
  TO PUBLIC
  WITH CHECK ((auth.uid() = user_id));

CREATE POLICY "Users see own settings" ON "public"."user_settings"
  FOR SELECT
  TO PUBLIC
  USING ((auth.uid() = user_id));

CREATE POLICY "Users update own settings" ON "public"."user_settings"
  FOR UPDATE
  TO PUBLIC
  USING ((auth.uid() = user_id));

CREATE POLICY "Campaign members can receive scoped broadcasts" ON "realtime"."messages"
  FOR SELECT
  TO "authenticated"
  USING (((EXTENSION = 'broadcast'::text) AND (auth.uid() IS NOT NULL) AND (((realtime.topic() ~~ 'messages:%'::text) AND (EXISTS ( SELECT 1
   FROM public.campaign_members cm
  WHERE ((cm.user_id = ( SELECT auth.uid() AS uid)) AND (realtime.topic() = ('messages:'::text || (cm.campaign_id)::text)))))) OR
    ((realtime.topic() ~~ 'music:%'::text) AND (EXISTS ( SELECT 1
   FROM public.campaign_members cm
  WHERE ((cm.user_id = ( SELECT auth.uid() AS uid)) AND (realtime.topic() = ('music:'::text || (cm.campaign_id)::text)))))) OR
    ((realtime.topic() ~~ 'fog:%'::text) AND (EXISTS ( SELECT 1
   FROM (public.scenes s
     JOIN public.campaign_members cm ON ((cm.campaign_id = s.campaign_id)))
  WHERE ((cm.user_id = ( SELECT auth.uid() AS uid)) AND (realtime.topic() = ('fog:'::text || (s.id)::text)))))) OR ((realtime.topic() ~~ 'tokens:%'::text) AND (EXISTS ( SELECT 1
   FROM (public.scenes s
     JOIN public.campaign_members cm ON ((cm.campaign_id = s.campaign_id)))
  WHERE ((cm.user_id = ( SELECT auth.uid() AS uid)) AND (realtime.topic() = ('tokens:'::text || (s.id)::text)))))) OR ((realtime.topic() ~~ 'walls:%'::text) AND (EXISTS ( SELECT 1
   FROM public.campaign_members cm
  WHERE ((cm.user_id = ( SELECT auth.uid() AS uid)) AND (realtime.topic() = ('walls:'::text || (cm.campaign_id)::text)))))) OR
    ((realtime.topic() ~~ 'summons:%'::text) AND (EXISTS ( SELECT 1
   FROM public.campaign_members cm
  WHERE ((cm.user_id = ( SELECT auth.uid() AS uid)) AND (cm.role = 'dm'::public.campaign_role) AND (realtime.topic() = ('summons:'::text || (cm.campaign_id)::text)))))) OR
    ((realtime.topic() ~~ 'token-owners:%'::text) AND (EXISTS ( SELECT 1
   FROM public.campaign_members cm
  WHERE ((cm.user_id = ( SELECT auth.uid() AS uid)) AND (realtime.topic() = ('token-owners:'::text || (cm.campaign_id)::text)))))) OR
    ((realtime.topic() ~~ 'handouts:%'::text) AND (EXISTS ( SELECT 1
   FROM public.campaign_members cm
  WHERE ((cm.user_id = ( SELECT auth.uid() AS uid)) AND (cm.role = 'dm'::public.campaign_role) AND (realtime.topic() = ('handouts:'::text || (cm.campaign_id)::text)))))) OR
    ((realtime.topic() ~~ 'handouts-visible:%'::text) AND (EXISTS ( SELECT 1
   FROM public.campaign_members cm
  WHERE ((cm.user_id = ( SELECT auth.uid() AS uid)) AND (realtime.topic() = ('handouts-visible:'::text || (cm.campaign_id)::text)))))))));

CREATE POLICY "Anyone can view avatars" ON "storage"."objects"
  FOR SELECT
  TO PUBLIC
  USING ((bucket_id = 'avatars'::text));

CREATE POLICY "Campaign DMs can delete handouts" ON "storage"."objects"
  FOR DELETE
  TO "authenticated"
  USING (((bucket_id = 'handouts'::text) AND (EXISTS ( SELECT 1
   FROM public.campaign_members cm
  WHERE ((cm.user_id = ( SELECT auth.uid() AS uid)) AND (cm.role = 'dm'::public.campaign_role) AND ((cm.campaign_id)::text = (storage.foldername(objects.name))[1]))))));

CREATE POLICY "Campaign DMs can delete music" ON "storage"."objects"
  FOR DELETE
  TO "authenticated"
  USING (((bucket_id = 'music'::text) AND (EXISTS ( SELECT 1
   FROM public.campaign_members cm
  WHERE ((cm.user_id = ( SELECT auth.uid() AS uid)) AND (cm.role = 'dm'::public.campaign_role) AND ((cm.campaign_id)::text = (storage.foldername(objects.name))[1]))))));

CREATE POLICY "Campaign DMs can delete scene maps" ON "storage"."objects"
  FOR DELETE
  TO "authenticated"
  USING (((bucket_id = 'scene-maps'::text) AND (EXISTS ( SELECT 1
   FROM public.campaign_members cm
  WHERE ((cm.user_id = ( SELECT auth.uid() AS uid)) AND (cm.role = 'dm'::public.campaign_role) AND ((cm.campaign_id)::text = (storage.foldername(objects.name))[1]))))));

CREATE POLICY "Campaign DMs can upload handouts" ON "storage"."objects"
  FOR INSERT
  TO "authenticated"
  WITH CHECK (((bucket_id = 'handouts'::text) AND ((storage.foldername(name))[1] IN ( SELECT (cm.campaign_id)::text AS campaign_id
   FROM public.campaign_members cm
  WHERE ((cm.user_id = ( SELECT auth.uid() AS uid)) AND (cm.role = 'dm'::public.campaign_role))))));

CREATE POLICY "Campaign DMs can upload music" ON "storage"."objects"
  FOR INSERT
  TO "authenticated"
  WITH CHECK (((bucket_id = 'music'::text) AND ((storage.foldername(name))[1] IN ( SELECT (cm.campaign_id)::text AS campaign_id
   FROM public.campaign_members cm
  WHERE ((cm.user_id = ( SELECT auth.uid() AS uid)) AND (cm.role = 'dm'::public.campaign_role))))));

CREATE POLICY "Campaign DMs can upload scene maps" ON "storage"."objects"
  FOR INSERT
  TO "authenticated"
  WITH CHECK (((bucket_id = 'scene-maps'::text) AND ((storage.foldername(name))[1] IN ( SELECT (cm.campaign_id)::text AS campaign_id
   FROM public.campaign_members cm
  WHERE ((cm.user_id = ( SELECT auth.uid() AS uid)) AND (cm.role = 'dm'::public.campaign_role))))));

CREATE POLICY "Campaign members can read music" ON "storage"."objects"
  FOR SELECT
  TO "authenticated"
  USING (((bucket_id = 'music'::text) AND (EXISTS ( SELECT 1
   FROM public.campaign_members cm
  WHERE ((cm.user_id = ( SELECT auth.uid() AS uid)) AND ((cm.campaign_id)::text = (storage.foldername(objects.name))[1]) AND (EXISTS ( SELECT 1
           FROM public.tracks t
          WHERE ((t.campaign_id = cm.campaign_id) AND ((t.audio_url = objects.name) OR (t.audio_url ~~ ('%/storage/v1/object/public/music/'::text || objects.name)))))))))));

CREATE POLICY "Campaign members can read scene maps" ON "storage"."objects"
  FOR SELECT
  TO "authenticated"
  USING (((bucket_id = 'scene-maps'::text) AND (EXISTS ( SELECT 1
   FROM (public.campaign_members cm
     JOIN public.scenes s ON ((s.campaign_id = cm.campaign_id)))
  WHERE
    ((cm.user_id = ( SELECT auth.uid() AS uid)) AND ((cm.campaign_id)::text = (storage.foldername(objects.name))[1]) AND ((s.image_url = objects.name) OR (s.image_url ~~
    ('%/storage/v1/object/public/scene-maps/'::text || objects.name))))))));

CREATE POLICY "Campaign members can read visible handouts" ON "storage"."objects"
  FOR SELECT
  TO "authenticated"
  USING (((bucket_id = 'handouts'::text) AND (EXISTS ( SELECT 1
   FROM public.campaign_members cm
  WHERE
    ((cm.user_id = ( SELECT auth.uid() AS uid)) AND ((cm.campaign_id)::text = (storage.foldername(objects.name))[1]) AND ((cm.role = 'dm'::public.campaign_role) OR (EXISTS ( SELECT
    1
           FROM public.handouts h
          WHERE
            ((h.campaign_id = cm.campaign_id) AND (h.is_visible = true) AND ((h.image_url = objects.name) OR (h.image_url ~~ ('%/storage/v1/object/public/handouts/'::text ||
            objects.name))))))))))));

CREATE POLICY "Users can delete own avatar" ON "storage"."objects"
  FOR DELETE
  TO PUBLIC
  USING (((bucket_id = 'avatars'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));

CREATE POLICY "Users can update own avatar" ON "storage"."objects"
  FOR UPDATE
  TO PUBLIC
  USING (((bucket_id = 'avatars'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));

CREATE POLICY "Users can upload own avatar" ON "storage"."objects"
  FOR INSERT
  TO PUBLIC
  WITH CHECK (((bucket_id = 'avatars'::text) AND (auth.role() = 'authenticated'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."campaign_members" TO "service_role";

REVOKE ALL ON TABLE "public"."campaign_members" FROM "anon";

GRANT SELECT ON TABLE "public"."campaign_members" TO "anon";

REVOKE ALL ON TABLE "public"."campaign_members" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."campaign_members" TO "authenticated";

REVOKE ALL ON TABLE "public"."campaign_members" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."campaign_members" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."campaigns_genre_backup" TO "service_role";

REVOKE ALL ON TABLE "public"."campaigns_genre_backup" FROM "anon";

GRANT SELECT ON TABLE "public"."campaigns_genre_backup" TO "anon";

REVOKE ALL ON TABLE "public"."campaigns_genre_backup" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."campaigns_genre_backup" TO "authenticated";

REVOKE ALL ON TABLE "public"."campaigns_genre_backup" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."campaigns_genre_backup" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."campaigns" TO "service_role";

REVOKE ALL ON TABLE "public"."campaigns" FROM "anon";

GRANT SELECT ON TABLE "public"."campaigns" TO "anon";

REVOKE ALL ON TABLE "public"."campaigns" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."campaigns" TO "authenticated";

REVOKE ALL ON TABLE "public"."campaigns" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."campaigns" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."chapters" TO "service_role";

REVOKE ALL ON TABLE "public"."chapters" FROM "anon";

GRANT SELECT ON TABLE "public"."chapters" TO "anon";

REVOKE ALL ON TABLE "public"."chapters" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."chapters" TO "authenticated";

REVOKE ALL ON TABLE "public"."chapters" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."chapters" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."characters" TO "service_role";

REVOKE ALL ON TABLE "public"."characters" FROM "anon";

GRANT SELECT ON TABLE "public"."characters" TO "anon";

REVOKE ALL ON TABLE "public"."characters" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."characters" TO "authenticated";

REVOKE ALL ON TABLE "public"."characters" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."characters" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."entities" TO "service_role";

REVOKE ALL ON TABLE "public"."entities" FROM "anon";

GRANT SELECT ON TABLE "public"."entities" TO "anon";

REVOKE ALL ON TABLE "public"."entities" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."entities" TO "authenticated";

REVOKE ALL ON TABLE "public"."entities" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."entities" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."entity_relations" TO "service_role";

REVOKE ALL ON TABLE "public"."entity_relations" FROM "anon";

GRANT SELECT ON TABLE "public"."entity_relations" TO "anon";

REVOKE ALL ON TABLE "public"."entity_relations" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."entity_relations" TO "authenticated";

REVOKE ALL ON TABLE "public"."entity_relations" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."entity_relations" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."entity_tags" TO "service_role";

REVOKE ALL ON TABLE "public"."entity_tags" FROM "anon";

GRANT SELECT ON TABLE "public"."entity_tags" TO "anon";

REVOKE ALL ON TABLE "public"."entity_tags" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."entity_tags" TO "authenticated";

REVOKE ALL ON TABLE "public"."entity_tags" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."entity_tags" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."entity_templates" TO "service_role";

REVOKE ALL ON TABLE "public"."entity_templates" FROM "anon";

GRANT SELECT ON TABLE "public"."entity_templates" TO "anon";

REVOKE ALL ON TABLE "public"."entity_templates" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."entity_templates" TO "authenticated";

REVOKE ALL ON TABLE "public"."entity_templates" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."entity_templates" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."fog_areas" TO "service_role";

REVOKE ALL ON TABLE "public"."fog_areas" FROM "anon";

GRANT SELECT ON TABLE "public"."fog_areas" TO "anon";

REVOKE ALL ON TABLE "public"."fog_areas" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."fog_areas" TO "authenticated";

REVOKE ALL ON TABLE "public"."fog_areas" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."fog_areas" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."handouts" TO "service_role";

REVOKE ALL ON TABLE "public"."handouts" FROM "anon";

GRANT SELECT ON TABLE "public"."handouts" TO "anon";

REVOKE ALL ON TABLE "public"."handouts" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."handouts" TO "authenticated";

REVOKE ALL ON TABLE "public"."handouts" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."handouts" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."initiative" TO "service_role";

REVOKE ALL ON TABLE "public"."initiative" FROM "anon";

GRANT SELECT ON TABLE "public"."initiative" TO "anon";

REVOKE ALL ON TABLE "public"."initiative" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."initiative" TO "authenticated";

REVOKE ALL ON TABLE "public"."initiative" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."initiative" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."messages" TO "service_role";

REVOKE ALL ON TABLE "public"."messages" FROM "anon";

GRANT SELECT ON TABLE "public"."messages" TO "anon";

REVOKE ALL ON TABLE "public"."messages" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."messages" TO "authenticated";

REVOKE ALL ON TABLE "public"."messages" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."messages" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."music_player_state" TO "service_role";

REVOKE ALL ON TABLE "public"."music_player_state" FROM "anon";

GRANT SELECT ON TABLE "public"."music_player_state" TO "anon";

REVOKE ALL ON TABLE "public"."music_player_state" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."music_player_state" TO "authenticated";

REVOKE ALL ON TABLE "public"."music_player_state" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."music_player_state" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."playlists" TO "service_role";

REVOKE ALL ON TABLE "public"."playlists" FROM "anon";

GRANT SELECT ON TABLE "public"."playlists" TO "anon";

REVOKE ALL ON TABLE "public"."playlists" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."playlists" TO "authenticated";

REVOKE ALL ON TABLE "public"."playlists" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."playlists" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."profiles" TO "service_role";

REVOKE ALL ON TABLE "public"."profiles" FROM "anon";

GRANT SELECT ON TABLE "public"."profiles" TO "anon";

REVOKE ALL ON TABLE "public"."profiles" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."profiles" TO "authenticated";

REVOKE ALL ON TABLE "public"."profiles" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."profiles" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."scene_walls" TO "service_role";

REVOKE ALL ON TABLE "public"."scene_walls" FROM "anon";

GRANT SELECT ON TABLE "public"."scene_walls" TO "anon";

REVOKE ALL ON TABLE "public"."scene_walls" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."scene_walls" TO "authenticated";

REVOKE ALL ON TABLE "public"."scene_walls" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."scene_walls" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."scenes" TO "service_role";

REVOKE ALL ON TABLE "public"."scenes" FROM "anon";

GRANT SELECT ON TABLE "public"."scenes" TO "anon";

REVOKE ALL ON TABLE "public"."scenes" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."scenes" TO "authenticated";

REVOKE ALL ON TABLE "public"."scenes" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."scenes" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."session_logs" TO "service_role";

REVOKE ALL ON TABLE "public"."session_logs" FROM "anon";

GRANT SELECT ON TABLE "public"."session_logs" TO "anon";

REVOKE ALL ON TABLE "public"."session_logs" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."session_logs" TO "authenticated";

REVOKE ALL ON TABLE "public"."session_logs" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."session_logs" TO "postgres";

REVOKE ALL ON TABLE "public"."session_recaps" FROM "authenticated";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."session_recaps" TO "service_role";

REVOKE ALL ("decisions") ON TABLE "public"."session_recaps" FROM "authenticated";

GRANT UPDATE ("decisions") ON TABLE "public"."session_recaps" TO "authenticated";

REVOKE ALL ("events") ON TABLE "public"."session_recaps" FROM "authenticated";

GRANT UPDATE ("events") ON TABLE "public"."session_recaps" TO "authenticated";

REVOKE ALL ("next_steps") ON TABLE "public"."session_recaps" FROM "authenticated";

GRANT UPDATE ("next_steps") ON TABLE "public"."session_recaps" TO "authenticated";

REVOKE ALL ("published") ON TABLE "public"."session_recaps" FROM "authenticated";

GRANT UPDATE ("published") ON TABLE "public"."session_recaps" TO "authenticated";

REVOKE ALL ("revision") ON TABLE "public"."session_recaps" FROM "authenticated";

GRANT UPDATE ("revision") ON TABLE "public"."session_recaps" TO "authenticated";

GRANT INSERT, SELECT ON TABLE "public"."session_recaps" TO "authenticated";

REVOKE ALL ON TABLE "public"."session_recaps" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."session_recaps" TO "postgres";

REVOKE ALL ON TABLE "public"."session_recaps" FROM "anon";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."session_rsvp" TO "service_role";

REVOKE ALL ON TABLE "public"."session_rsvp" FROM "anon";

GRANT SELECT ON TABLE "public"."session_rsvp" TO "anon";

REVOKE ALL ON TABLE "public"."session_rsvp" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."session_rsvp" TO "authenticated";

REVOKE ALL ON TABLE "public"."session_rsvp" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."session_rsvp" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."sessions" TO "service_role";

REVOKE ALL ON TABLE "public"."sessions" FROM "anon";

GRANT SELECT ON TABLE "public"."sessions" TO "anon";

REVOKE ALL ON TABLE "public"."sessions" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."sessions" TO "authenticated";

REVOKE ALL ON TABLE "public"."sessions" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."sessions" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."srd_backgrounds" TO "service_role";

REVOKE ALL ON TABLE "public"."srd_backgrounds" FROM "anon";

GRANT SELECT ON TABLE "public"."srd_backgrounds" TO "anon";

REVOKE ALL ON TABLE "public"."srd_backgrounds" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."srd_backgrounds" TO "authenticated";

REVOKE ALL ON TABLE "public"."srd_backgrounds" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."srd_backgrounds" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."srd_classes" TO "service_role";

REVOKE ALL ON TABLE "public"."srd_classes" FROM "anon";

GRANT SELECT ON TABLE "public"."srd_classes" TO "anon";

REVOKE ALL ON TABLE "public"."srd_classes" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."srd_classes" TO "authenticated";

REVOKE ALL ON TABLE "public"."srd_classes" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."srd_classes" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."srd_items" TO "service_role";

REVOKE ALL ON TABLE "public"."srd_items" FROM "anon";

GRANT SELECT ON TABLE "public"."srd_items" TO "anon";

REVOKE ALL ON TABLE "public"."srd_items" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."srd_items" TO "authenticated";

REVOKE ALL ON TABLE "public"."srd_items" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."srd_items" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."srd_monsters" TO "service_role";

REVOKE ALL ON TABLE "public"."srd_monsters" FROM "anon";

GRANT SELECT ON TABLE "public"."srd_monsters" TO "anon";

REVOKE ALL ON TABLE "public"."srd_monsters" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."srd_monsters" TO "authenticated";

REVOKE ALL ON TABLE "public"."srd_monsters" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."srd_monsters" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."srd_species" TO "service_role";

REVOKE ALL ON TABLE "public"."srd_species" FROM "anon";

GRANT SELECT ON TABLE "public"."srd_species" TO "anon";

REVOKE ALL ON TABLE "public"."srd_species" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."srd_species" TO "authenticated";

REVOKE ALL ON TABLE "public"."srd_species" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."srd_species" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."srd_spells" TO "service_role";

REVOKE ALL ON TABLE "public"."srd_spells" FROM "anon";

GRANT SELECT ON TABLE "public"."srd_spells" TO "anon";

REVOKE ALL ON TABLE "public"."srd_spells" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."srd_spells" TO "authenticated";

REVOKE ALL ON TABLE "public"."srd_spells" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."srd_spells" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."summon_requests" TO "service_role";

REVOKE ALL ON TABLE "public"."summon_requests" FROM "anon";

GRANT SELECT ON TABLE "public"."summon_requests" TO "anon";

REVOKE ALL ON TABLE "public"."summon_requests" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."summon_requests" TO "authenticated";

REVOKE ALL ON TABLE "public"."summon_requests" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."summon_requests" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."tags" TO "service_role";

REVOKE ALL ON TABLE "public"."tags" FROM "anon";

GRANT SELECT ON TABLE "public"."tags" TO "anon";

REVOKE ALL ON TABLE "public"."tags" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."tags" TO "authenticated";

REVOKE ALL ON TABLE "public"."tags" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."tags" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."token_owners" TO "service_role";

REVOKE ALL ON TABLE "public"."token_owners" FROM "anon";

GRANT SELECT ON TABLE "public"."token_owners" TO "anon";

REVOKE ALL ON TABLE "public"."token_owners" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."token_owners" TO "authenticated";

REVOKE ALL ON TABLE "public"."token_owners" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."token_owners" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."tokens" TO "service_role";

REVOKE ALL ON TABLE "public"."tokens" FROM "anon";

GRANT SELECT ON TABLE "public"."tokens" TO "anon";

REVOKE ALL ON TABLE "public"."tokens" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."tokens" TO "authenticated";

REVOKE ALL ON TABLE "public"."tokens" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."tokens" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."tracks" TO "service_role";

REVOKE ALL ON TABLE "public"."tracks" FROM "anon";

GRANT SELECT ON TABLE "public"."tracks" TO "anon";

REVOKE ALL ON TABLE "public"."tracks" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."tracks" TO "authenticated";

REVOKE ALL ON TABLE "public"."tracks" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."tracks" TO "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."user_settings" TO "service_role";

REVOKE ALL ON TABLE "public"."user_settings" FROM "anon";

GRANT SELECT ON TABLE "public"."user_settings" TO "anon";

REVOKE ALL ON TABLE "public"."user_settings" FROM "authenticated";

GRANT DELETE, INSERT, SELECT, UPDATE ON TABLE "public"."user_settings" TO "authenticated";

REVOKE ALL ON TABLE "public"."user_settings" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."user_settings" TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."apply_token_hp_atomic"(uuid, uuid, integer, text, integer) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."apply_token_hp_atomic"(uuid, uuid, integer, text, integer) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."apply_token_hp_atomic"(uuid, uuid, integer, text, integer) TO "postgres";

REVOKE ALL ON FUNCTION "public"."apply_token_hp_atomic"(uuid, uuid, integer, text, integer) FROM PUBLIC, "anon", "service_role";

GRANT EXECUTE ON FUNCTION "public"."assert_entity_link_integrity"() TO "service_role";

REVOKE ALL ON FUNCTION "public"."assert_entity_link_integrity"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."assert_entity_link_integrity"() TO "postgres";

REVOKE ALL ON FUNCTION "public"."assert_entity_link_integrity"() FROM PUBLIC, "anon", "authenticated";

GRANT EXECUTE ON FUNCTION "public"."broadcast_fog_changes"() TO "service_role";

REVOKE ALL ON FUNCTION "public"."broadcast_fog_changes"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."broadcast_fog_changes"() TO "postgres";

REVOKE ALL ON FUNCTION "public"."broadcast_fog_changes"() FROM PUBLIC, "anon", "authenticated";

GRANT EXECUTE ON FUNCTION "public"."broadcast_handout_changes"() TO "service_role";

REVOKE ALL ON FUNCTION "public"."broadcast_handout_changes"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."broadcast_handout_changes"() TO "postgres";

REVOKE ALL ON FUNCTION "public"."broadcast_handout_changes"() FROM PUBLIC, "anon", "authenticated";

GRANT EXECUTE ON FUNCTION "public"."broadcast_message_changes"() TO "service_role";

REVOKE ALL ON FUNCTION "public"."broadcast_message_changes"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."broadcast_message_changes"() TO "postgres";

REVOKE ALL ON FUNCTION "public"."broadcast_message_changes"() FROM PUBLIC, "anon", "authenticated";

GRANT EXECUTE ON FUNCTION "public"."broadcast_music_state"() TO "service_role";

REVOKE ALL ON FUNCTION "public"."broadcast_music_state"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."broadcast_music_state"() TO "postgres";

REVOKE ALL ON FUNCTION "public"."broadcast_music_state"() FROM PUBLIC, "anon", "authenticated";

GRANT EXECUTE ON FUNCTION "public"."broadcast_scene_walls"() TO "service_role";

REVOKE ALL ON FUNCTION "public"."broadcast_scene_walls"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."broadcast_scene_walls"() TO "postgres";

REVOKE ALL ON FUNCTION "public"."broadcast_scene_walls"() FROM PUBLIC, "anon", "authenticated";

GRANT EXECUTE ON FUNCTION "public"."broadcast_summon_requests"() TO "service_role";

REVOKE ALL ON FUNCTION "public"."broadcast_summon_requests"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."broadcast_summon_requests"() TO "postgres";

REVOKE ALL ON FUNCTION "public"."broadcast_summon_requests"() FROM PUBLIC, "anon", "authenticated";

GRANT EXECUTE ON FUNCTION "public"."broadcast_token_changes"() TO "service_role";

REVOKE ALL ON FUNCTION "public"."broadcast_token_changes"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."broadcast_token_changes"() TO "postgres";

REVOKE ALL ON FUNCTION "public"."broadcast_token_changes"() FROM PUBLIC, "anon", "authenticated";

GRANT EXECUTE ON FUNCTION "public"."broadcast_token_owners"() TO "service_role";

REVOKE ALL ON FUNCTION "public"."broadcast_token_owners"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."broadcast_token_owners"() TO "postgres";

REVOKE ALL ON FUNCTION "public"."broadcast_token_owners"() FROM PUBLIC, "anon", "authenticated";

GRANT EXECUTE ON FUNCTION "public"."count_entity_backlinks"(uuid) TO "authenticated";

GRANT EXECUTE ON FUNCTION "public"."count_entity_backlinks"(uuid) TO "service_role";

REVOKE ALL ON FUNCTION "public"."count_entity_backlinks"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."count_entity_backlinks"(uuid) TO "postgres";

REVOKE ALL ON FUNCTION "public"."count_entity_backlinks"(uuid) FROM PUBLIC, "anon";

GRANT EXECUTE ON FUNCTION "public"."find_entity_backlinks"(uuid) TO "authenticated";

GRANT EXECUTE ON FUNCTION "public"."find_entity_backlinks"(uuid) TO "service_role";

REVOKE ALL ON FUNCTION "public"."find_entity_backlinks"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."find_entity_backlinks"(uuid) TO "postgres";

REVOKE ALL ON FUNCTION "public"."find_entity_backlinks"(uuid) FROM PUBLIC, "anon";

GRANT EXECUTE ON FUNCTION "public"."get_campaign_stats"(uuid) TO "authenticated";

GRANT EXECUTE ON FUNCTION "public"."get_campaign_stats"(uuid) TO "service_role";

REVOKE ALL ON FUNCTION "public"."get_campaign_stats"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."get_campaign_stats"(uuid) TO "postgres";

REVOKE ALL ON FUNCTION "public"."get_campaign_stats"(uuid) FROM PUBLIC, "anon";

GRANT EXECUTE ON FUNCTION "public"."get_campaign_tags"(uuid) TO "authenticated";

GRANT EXECUTE ON FUNCTION "public"."get_campaign_tags"(uuid) TO "service_role";

REVOKE ALL ON FUNCTION "public"."get_campaign_tags"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."get_campaign_tags"(uuid) TO "postgres";

REVOKE ALL ON FUNCTION "public"."get_campaign_tags"(uuid) FROM PUBLIC, "anon";

GRANT EXECUTE ON FUNCTION "public"."get_chapter_entities"(uuid) TO "authenticated";

GRANT EXECUTE ON FUNCTION "public"."get_chapter_entities"(uuid) TO "service_role";

REVOKE ALL ON FUNCTION "public"."get_chapter_entities"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."get_chapter_entities"(uuid) TO "postgres";

REVOKE ALL ON FUNCTION "public"."get_chapter_entities"(uuid) FROM PUBLIC, "anon";

GRANT EXECUTE ON FUNCTION "public"."get_entities_tags_map"(uuid) TO "authenticated";

GRANT EXECUTE ON FUNCTION "public"."get_entities_tags_map"(uuid) TO "service_role";

REVOKE ALL ON FUNCTION "public"."get_entities_tags_map"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."get_entities_tags_map"(uuid) TO "postgres";

REVOKE ALL ON FUNCTION "public"."get_entities_tags_map"(uuid) FROM PUBLIC, "anon";

GRANT EXECUTE ON FUNCTION "public"."get_entity_relations"(uuid) TO "authenticated";

GRANT EXECUTE ON FUNCTION "public"."get_entity_relations"(uuid) TO "service_role";

REVOKE ALL ON FUNCTION "public"."get_entity_relations"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."get_entity_relations"(uuid) TO "postgres";

REVOKE ALL ON FUNCTION "public"."get_entity_relations"(uuid) FROM PUBLIC, "anon";

GRANT EXECUTE ON FUNCTION "public"."get_entity_tags"(uuid) TO "authenticated";

GRANT EXECUTE ON FUNCTION "public"."get_entity_tags"(uuid) TO "service_role";

REVOKE ALL ON FUNCTION "public"."get_entity_tags"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."get_entity_tags"(uuid) TO "postgres";

REVOKE ALL ON FUNCTION "public"."get_entity_tags"(uuid) FROM PUBLIC, "anon";

GRANT EXECUTE ON FUNCTION "public"."get_location_descendants"(uuid) TO "authenticated";

GRANT EXECUTE ON FUNCTION "public"."get_location_descendants"(uuid) TO "service_role";

REVOKE ALL ON FUNCTION "public"."get_location_descendants"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."get_location_descendants"(uuid) TO "postgres";

REVOKE ALL ON FUNCTION "public"."get_location_descendants"(uuid) FROM PUBLIC, "anon";

GRANT EXECUTE ON FUNCTION "public"."get_location_path"(uuid) TO "authenticated";

GRANT EXECUTE ON FUNCTION "public"."get_location_path"(uuid) TO "service_role";

REVOKE ALL ON FUNCTION "public"."get_location_path"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."get_location_path"(uuid) TO "postgres";

REVOKE ALL ON FUNCTION "public"."get_location_path"(uuid) FROM PUBLIC, "anon";

GRANT EXECUTE ON FUNCTION "public"."handle_new_campaign"() TO PUBLIC, "anon", "authenticated";

GRANT EXECUTE ON FUNCTION "public"."handle_new_campaign"() TO "service_role";

REVOKE ALL ON FUNCTION "public"."handle_new_campaign"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."handle_new_campaign"() TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."handle_new_user_settings"() TO PUBLIC, "anon", "authenticated";

GRANT EXECUTE ON FUNCTION "public"."handle_new_user_settings"() TO "service_role";

REVOKE ALL ON FUNCTION "public"."handle_new_user_settings"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."handle_new_user_settings"() TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."handle_new_user"() TO PUBLIC, "anon", "authenticated";

GRANT EXECUTE ON FUNCTION "public"."handle_new_user"() TO "service_role";

REVOKE ALL ON FUNCTION "public"."handle_new_user"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."handle_new_user"() TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."is_campaign_dm"(uuid) TO PUBLIC, "anon", "authenticated";

GRANT EXECUTE ON FUNCTION "public"."is_campaign_dm"(uuid) TO "service_role";

REVOKE ALL ON FUNCTION "public"."is_campaign_dm"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."is_campaign_dm"(uuid) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."join_campaign_by_code"(text) TO "authenticated";

GRANT EXECUTE ON FUNCTION "public"."join_campaign_by_code"(text) TO "service_role";

REVOKE ALL ON FUNCTION "public"."join_campaign_by_code"(text) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."join_campaign_by_code"(text) TO "postgres";

REVOKE ALL ON FUNCTION "public"."join_campaign_by_code"(text) FROM PUBLIC, "anon";

GRANT EXECUTE ON FUNCTION "public"."set_relation_campaign"() TO PUBLIC, "anon", "authenticated";

GRANT EXECUTE ON FUNCTION "public"."set_relation_campaign"() TO "service_role";

REVOKE ALL ON FUNCTION "public"."set_relation_campaign"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."set_relation_campaign"() TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."set_updated_at"() TO PUBLIC, "anon", "authenticated";

GRANT EXECUTE ON FUNCTION "public"."set_updated_at"() TO "service_role";

REVOKE ALL ON FUNCTION "public"."set_updated_at"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."set_updated_at"() TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."update_character_data_cas"(uuid, uuid, jsonb, jsonb) TO "authenticated";

GRANT EXECUTE ON FUNCTION "public"."update_character_data_cas"(uuid, uuid, jsonb, jsonb) TO "service_role";

REVOKE ALL ON FUNCTION "public"."update_character_data_cas"(uuid, uuid, jsonb, jsonb) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."update_character_data_cas"(uuid, uuid, jsonb, jsonb) TO "postgres";

REVOKE ALL ON FUNCTION "public"."update_character_data_cas"(uuid, uuid, jsonb, jsonb) FROM PUBLIC, "anon";

GRANT EXECUTE ON FUNCTION "public"."update_character_identity_atomic"(uuid, uuid, text, text) TO "authenticated";

GRANT EXECUTE ON FUNCTION "public"."update_character_identity_atomic"(uuid, uuid, text, text) TO "service_role";

REVOKE ALL ON FUNCTION "public"."update_character_identity_atomic"(uuid, uuid, text, text) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."update_character_identity_atomic"(uuid, uuid, text, text) TO "postgres";

REVOKE ALL ON FUNCTION "public"."update_character_identity_atomic"(uuid, uuid, text, text) FROM PUBLIC, "anon";

GRANT EXECUTE ON FUNCTION "public"."user_campaign_ids"() TO PUBLIC, "anon", "authenticated";

GRANT EXECUTE ON FUNCTION "public"."user_campaign_ids"() TO "service_role";

REVOKE ALL ON FUNCTION "public"."user_campaign_ids"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."user_campaign_ids"() TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."user_dm_campaign_ids"() TO PUBLIC, "anon", "authenticated";

GRANT EXECUTE ON FUNCTION "public"."user_dm_campaign_ids"() TO "service_role";

REVOKE ALL ON FUNCTION "public"."user_dm_campaign_ids"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."user_dm_campaign_ids"() TO "postgres";

ALTER PUBLICATION "supabase_realtime" ADD TABLE "public"."chapters";

ALTER PUBLICATION "supabase_realtime" ADD TABLE "public"."entities";

ALTER PUBLICATION "supabase_realtime" ADD TABLE "public"."initiative";

ALTER PUBLICATION "supabase_realtime" ADD TABLE "public"."messages";

ALTER PUBLICATION "supabase_realtime" ADD TABLE "public"."tokens";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT SELECT, UPDATE, USAGE ON SEQUENCES TO "anon";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT SELECT, UPDATE, USAGE ON SEQUENCES TO "authenticated";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT SELECT, UPDATE, USAGE ON SEQUENCES TO "service_role";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" REVOKE ALL ON FUNCTIONS FROM PUBLIC;

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT EXECUTE ON FUNCTIONS TO "anon";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT EXECUTE ON FUNCTIONS TO "authenticated";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT EXECUTE ON FUNCTIONS TO "service_role";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT SELECT ON TABLES TO "anon";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT DELETE, INSERT, SELECT, UPDATE ON TABLES TO "authenticated";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLES TO "service_role";
