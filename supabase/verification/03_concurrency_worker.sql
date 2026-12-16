-- One independent session and one transaction.
-- The runner starts several substituted copies at the same database-clock barrier.
-- create_ticket() and the manifest insert commit together, or both roll back.

BEGIN;

DO $$
BEGIN
  IF position('__' IN '__RUN_ID__') > 0
    OR position('__' IN '__USER_ID__') > 0
    OR position('__' IN '__CLIENT_ID__') > 0
    OR position('__' IN '__SEVERITY_ID__') > 0
    OR position('__' IN '__SUMMARY__') > 0
    OR position('__' IN '__BARRIER__') > 0
    OR position('__' IN '__SLOT__') > 0
  THEN
    RAISE EXCEPTION 'concurrency worker tokens were not replaced';
  END IF;
END;
$$;

CREATE TEMP TABLE concurrency_result (
  backend_pid integer,
  call_started timestamptz,
  call_finished timestamptz,
  ticket_id uuid
);

SELECT set_config('request.jwt.claim.sub', '__USER_ID__', true);
SELECT set_config(
  'request.jwt.claims',
  '{"sub":"__USER_ID__","role":"authenticated"}',
  true
);

SELECT pg_catalog.pg_sleep(
  GREATEST(
    0,
    EXTRACT(EPOCH FROM (timestamptz '__BARRIER__' - pg_catalog.clock_timestamp()))
  )
);

INSERT INTO concurrency_result (backend_pid, call_started, ticket_id)
SELECT
  pg_backend_pid(),
  pg_catalog.clock_timestamp(),
  public.create_ticket(
    '__SUMMARY__',
    '__RUN_ID__',
    '__CLIENT_ID__'::uuid,
    NULL,
    '__SEVERITY_ID__'::uuid
  );

INSERT INTO public.phase3b_concurrency_ticket (run_id, ticket_id, worker_slot)
SELECT
  '__RUN_ID__'::uuid,
  ticket_id,
  __SLOT__
FROM concurrency_result;

UPDATE concurrency_result
SET call_finished = pg_catalog.clock_timestamp();

COMMIT;

SELECT
  r.backend_pid,
  r.call_started,
  r.call_finished,
  t.id AS ticket_id,
  t.ticket_number,
  t.issue_summary,
  m.run_id,
  m.worker_slot
FROM concurrency_result AS r
JOIN public.tickets AS t ON t.id = r.ticket_id
JOIN public.phase3b_concurrency_ticket AS m
  ON m.ticket_id = t.id
 AND m.run_id = '__RUN_ID__'::uuid;
