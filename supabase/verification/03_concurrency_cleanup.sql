-- Deletes only this run's manifest ticket IDs and this run's fixture rows.
-- Does not match ticket summaries. Does not update ticket_number_sequences.
-- Sequence gaps remain. Idempotent when the fixture was never committed.

BEGIN;

DO $$
DECLARE
  v_run_id uuid := '__RUN_ID__'::uuid;
  v_user_id uuid := '__USER_ID__'::uuid;
  v_client_id uuid := '__CLIENT_ID__'::uuid;
  v_ids uuid[];
  v_manifest_rows integer := 0;
  v_table_remains boolean := false;
BEGIN
  IF position('__' IN '__RUN_ID__') > 0
    OR position('__' IN '__USER_ID__') > 0
    OR position('__' IN '__USER_EMAIL__') > 0
    OR position('__' IN '__CLIENT_ID__') > 0
    OR position('__' IN '__CLIENT_CODE__') > 0
  THEN
    RAISE EXCEPTION 'concurrency cleanup tokens were not replaced';
  END IF;

  IF to_regclass('public.phase3b_concurrency_ticket') IS NOT NULL THEN
    SELECT array_agg(ticket_id)
      INTO v_ids
    FROM public.phase3b_concurrency_ticket
    WHERE run_id = v_run_id;

    IF v_ids IS NOT NULL THEN
      DELETE FROM public.ticket_status_events WHERE ticket_id = ANY (v_ids);
      DELETE FROM public.ticket_assignment_events WHERE ticket_id = ANY (v_ids);
      DELETE FROM public.ticket_field_change_events WHERE ticket_id = ANY (v_ids);
      DELETE FROM public.ticket_comments WHERE ticket_id = ANY (v_ids);
      DELETE FROM public.tickets WHERE id = ANY (v_ids);
      DELETE FROM public.phase3b_concurrency_ticket WHERE run_id = v_run_id;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM public.phase3b_concurrency_ticket) THEN
      DROP TABLE public.phase3b_concurrency_ticket;
    ELSE
      SELECT count(*)
        INTO v_manifest_rows
      FROM public.phase3b_concurrency_ticket
      WHERE run_id = v_run_id;
    END IF;
  END IF;

  v_table_remains := to_regclass('public.phase3b_concurrency_ticket') IS NOT NULL;

  DELETE FROM public.client_cs_users
  WHERE client_id = v_client_id
    AND user_id = v_user_id;

  DELETE FROM public.clients
  WHERE id = v_client_id
    AND code = '__CLIENT_CODE__';

  DELETE FROM public.profiles
  WHERE id = v_user_id
    AND lower(email) = lower('__USER_EMAIL__');

  IF to_regclass('auth.identities') IS NOT NULL THEN
    DELETE FROM auth.identities WHERE user_id = v_user_id;
  END IF;

  DELETE FROM auth.users
  WHERE id = v_user_id
    AND lower(email) = lower('__USER_EMAIL__');

  CREATE TEMP TABLE concurrency_cleanup_report (
    auth_user_remains boolean,
    profile_remains boolean,
    client_remains boolean,
    mapping_remains boolean,
    manifest_table_remains boolean,
    manifest_rows_remaining integer,
    sequence_last_value bigint
  );

  INSERT INTO concurrency_cleanup_report
  SELECT
    EXISTS (
      SELECT 1 FROM auth.users
      WHERE id = v_user_id
         OR lower(email) = lower('__USER_EMAIL__')
    ),
    EXISTS (
      SELECT 1 FROM public.profiles
      WHERE id = v_user_id
         OR lower(email) = lower('__USER_EMAIL__')
    ),
    EXISTS (
      SELECT 1 FROM public.clients
      WHERE id = v_client_id
         OR code = '__CLIENT_CODE__'
    ),
    EXISTS (
      SELECT 1 FROM public.client_cs_users
      WHERE client_id = v_client_id
         OR user_id = v_user_id
    ),
    v_table_remains,
    v_manifest_rows,
    (
      SELECT last_value
      FROM public.ticket_number_sequences
      WHERE scope_key = '2026'
    );
END;
$$;

COMMIT;

SELECT * FROM concurrency_cleanup_report;
