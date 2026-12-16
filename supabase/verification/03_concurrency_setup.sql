-- One transaction. Inserts the fixture for a single run id, or rolls all of it back.
-- Does not allocate a ticket number and does not change ticket id settings.
-- The runner replaces every __TOKEN__ before execution.

BEGIN;

DO $$
BEGIN
  IF position('__' IN '__RUN_ID__') > 0
    OR position('__' IN '__USER_ID__') > 0
    OR position('__' IN '__USER_EMAIL__') > 0
    OR position('__' IN '__CLIENT_ID__') > 0
    OR position('__' IN '__CLIENT_CODE__') > 0
  THEN
    RAISE EXCEPTION 'concurrency setup tokens were not replaced';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM auth.users AS u
    WHERE u.id = '__USER_ID__'::uuid
       OR lower(u.email) = lower('__USER_EMAIL__')
  ) THEN
    RAISE EXCEPTION 'fixture auth user id or email already exists';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.profiles AS p
    WHERE p.id = '__USER_ID__'::uuid
       OR lower(p.email) = lower('__USER_EMAIL__')
  ) THEN
    RAISE EXCEPTION 'fixture profile id or email already exists';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.clients AS c
    WHERE c.id = '__CLIENT_ID__'::uuid
       OR c.code = '__CLIENT_CODE__'
  ) THEN
    RAISE EXCEPTION 'fixture client id or code already exists';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.client_cs_users AS m
    WHERE m.client_id = '__CLIENT_ID__'::uuid
       OR m.user_id = '__USER_ID__'::uuid
  ) THEN
    RAISE EXCEPTION 'fixture client mapping already exists';
  END IF;

  IF to_regclass('public.phase3b_concurrency_ticket') IS NOT NULL THEN
    RAISE EXCEPTION 'concurrency manifest table already exists from an unfinished run';
  END IF;
END;
$$;

INSERT INTO auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
  created_at, updated_at, confirmation_token, email_change,
  email_change_token_new, recovery_token
)
VALUES (
  '00000000-0000-0000-0000-000000000000',
  '__USER_ID__'::uuid,
  'authenticated',
  'authenticated',
  '__USER_EMAIL__',
  '',
  pg_catalog.now(),
  '{"provider":"email","providers":["email"]}'::jsonb,
  jsonb_build_object('concurrency_run_id', '__RUN_ID__'),
  pg_catalog.now(),
  pg_catalog.now(),
  '',
  '',
  '',
  ''
);

INSERT INTO public.profiles (id, email, full_name, role_id)
SELECT
  '__USER_ID__'::uuid,
  '__USER_EMAIL__',
  'Concurrency CS',
  r.id
FROM public.roles AS r
WHERE r.code = 'cs';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.profiles WHERE id = '__USER_ID__'::uuid
  ) THEN
    RAISE EXCEPTION 'cs role is missing; fixture profile was not created';
  END IF;
END;
$$;

INSERT INTO public.clients (id, name, code)
VALUES (
  '__CLIENT_ID__'::uuid,
  'Concurrency Client',
  '__CLIENT_CODE__'
);

INSERT INTO public.client_cs_users (client_id, user_id)
VALUES (
  '__CLIENT_ID__'::uuid,
  '__USER_ID__'::uuid
);

-- Same-transaction record of each worker ticket. Not a migration.
-- Client roles receive no privileges. Cleanup drops the table.
CREATE TABLE public.phase3b_concurrency_ticket (
  run_id uuid NOT NULL,
  ticket_id uuid NOT NULL,
  worker_slot integer NOT NULL,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  PRIMARY KEY (run_id, ticket_id)
);

REVOKE ALL ON TABLE public.phase3b_concurrency_ticket FROM PUBLIC, anon, authenticated, service_role;
ALTER TABLE public.phase3b_concurrency_ticket ENABLE ROW LEVEL SECURITY;

COMMIT;

SELECT
  '__RUN_ID__'::uuid AS run_id,
  '__USER_ID__'::uuid AS user_id,
  '__CLIENT_ID__'::uuid AS client_id,
  (SELECT id FROM public.severities WHERE code = 'high' AND is_active) AS severity_id;
