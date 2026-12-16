-- Read-only collision check for one concurrency run. The runner executes this
-- before setup. A row of true means stop. This file does not insert or update.

SELECT
  position('__' IN '__RUN_ID__') > 0 AS tokens_not_replaced,
  EXISTS (
    SELECT 1
    FROM auth.users AS u
    WHERE u.id = '__USER_ID__'::uuid
       OR lower(u.email) = lower('__USER_EMAIL__')
  ) AS auth_user_collision,
  EXISTS (
    SELECT 1
    FROM public.profiles AS p
    WHERE p.id = '__USER_ID__'::uuid
       OR lower(p.email) = lower('__USER_EMAIL__')
  ) AS profile_collision,
  EXISTS (
    SELECT 1
    FROM public.clients AS c
    WHERE c.id = '__CLIENT_ID__'::uuid
       OR c.code = '__CLIENT_CODE__'
  ) AS client_collision,
  EXISTS (
    SELECT 1
    FROM public.client_cs_users AS m
    WHERE m.client_id = '__CLIENT_ID__'::uuid
       OR m.user_id = '__USER_ID__'::uuid
  ) AS mapping_collision,
  to_regclass('public.phase3b_concurrency_ticket') IS NOT NULL AS manifest_table_exists;
