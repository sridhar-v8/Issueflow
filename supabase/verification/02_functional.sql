-- Functional scenarios from the approved Phase 3A design, sections 14.2–14.7.
-- Run once, as the migration owner, after the migrations. The transaction rolls back.
-- Do not commit it.
--
-- Direct privilege denials use set_config('role', 'authenticated').
-- Visibility uses auth.uid() through request.jwt.claim.sub. Do not judge visibility
-- from a table-owner SELECT, because the owner bypasses RLS.
-- Two-session concurrency of allocate_ticket_number() is described at the end and
-- is not executed by this single session.

BEGIN;

CREATE TEMP TABLE phase3b_ids (
  key text PRIMARY KEY,
  id uuid
) ON COMMIT DROP;

INSERT INTO auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
  created_at, updated_at, confirmation_token, email_change,
  email_change_token_new, recovery_token
)
VALUES
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000a1', 'authenticated', 'authenticated', 'admin1.phase3b@example.com', '', pg_catalog.now(), '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, pg_catalog.now(), pg_catalog.now(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000a2', 'authenticated', 'authenticated', 'admin2.phase3b@example.com', '', pg_catalog.now(), '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, pg_catalog.now(), pg_catalog.now(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000c1', 'authenticated', 'authenticated', 'cs1.phase3b@example.com', '', pg_catalog.now(), '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, pg_catalog.now(), pg_catalog.now(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000c2', 'authenticated', 'authenticated', 'cs2.phase3b@example.com', '', pg_catalog.now(), '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, pg_catalog.now(), pg_catalog.now(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000b1', 'authenticated', 'authenticated', 'qa1.phase3b@example.com', '', pg_catalog.now(), '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, pg_catalog.now(), pg_catalog.now(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000d1', 'authenticated', 'authenticated', 'dev1.phase3b@example.com', '', pg_catalog.now(), '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, pg_catalog.now(), pg_catalog.now(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000d2', 'authenticated', 'authenticated', 'dev2.phase3b@example.com', '', pg_catalog.now(), '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, pg_catalog.now(), pg_catalog.now(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-0000-0000-0000000000e1', 'authenticated', 'authenticated', 'invitee.phase3b@example.com', '', pg_catalog.now(), '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, pg_catalog.now(), pg_catalog.now(), '', '', '', '');

-- The first Admin has no existing Admin to call. This matches direct provisioning.
INSERT INTO public.profiles (id, email, full_name, role_id)
SELECT
  '00000000-0000-0000-0000-0000000000a1',
  'admin1.phase3b@example.com',
  'Admin One',
  r.id
FROM public.roles AS r
WHERE r.code = 'admin';

SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', true);
SELECT set_config(
  'request.jwt.claims',
  '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}',
  true
);

SELECT public.admin_provision_profile(u.id, u.email, u.full_name, r.id)
FROM (
  VALUES
    ('00000000-0000-0000-0000-0000000000a2'::uuid, 'admin2.phase3b@example.com', 'Admin Two', 'admin'),
    ('00000000-0000-0000-0000-0000000000c1'::uuid, 'cs1.phase3b@example.com', 'CS One', 'cs'),
    ('00000000-0000-0000-0000-0000000000c2'::uuid, 'cs2.phase3b@example.com', 'CS Two', 'cs'),
    ('00000000-0000-0000-0000-0000000000b1'::uuid, 'qa1.phase3b@example.com', 'QA One', 'qa'),
    ('00000000-0000-0000-0000-0000000000d1'::uuid, 'dev1.phase3b@example.com', 'Dev One', 'developer'),
    ('00000000-0000-0000-0000-0000000000d2'::uuid, 'dev2.phase3b@example.com', 'Dev Two', 'developer')
) AS u(id, email, full_name, role_code)
JOIN public.roles AS r ON r.code = u.role_code;

INSERT INTO phase3b_ids (key, id)
SELECT 'client', public.admin_upsert_master_data(
  'client',
  '{"name":"ABC","code":"ABC","is_active":true}'::jsonb
);

SELECT public.admin_upsert_master_data(
  'client_cs_user',
  jsonb_build_object(
    'client_id', (SELECT id FROM phase3b_ids WHERE key = 'client'),
    'user_id', '00000000-0000-0000-0000-0000000000c1'
  )
);

SELECT public.admin_upsert_master_data(
  'client_cs_user',
  jsonb_build_object(
    'client_id', (SELECT id FROM phase3b_ids WHERE key = 'client'),
    'user_id', '00000000-0000-0000-0000-0000000000c2'
  )
);

INSERT INTO phase3b_ids (key, id)
SELECT 'unmapped_client', public.admin_upsert_master_data(
  'client',
  '{"name":"Unmapped","code":"UNMAPPED","is_active":true}'::jsonb
);

SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000c1', true);
SELECT set_config(
  'request.jwt.claims',
  '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}',
  true
);

DO $$
BEGIN
  BEGIN
    PERFORM public.create_ticket(
      'Unmapped client issue',
      NULL,
      (SELECT id FROM phase3b_ids WHERE key = 'unmapped_client'),
      NULL,
      (SELECT id FROM public.severities WHERE code = 'high')
    );
    RAISE EXCEPTION 'cs created a ticket for an unmapped client';
  EXCEPTION
    WHEN insufficient_privilege THEN
      NULL;
  END;
END;
$$;

INSERT INTO phase3b_ids (key, id)
SELECT 'ticket', public.create_ticket(
  'Mapped client issue',
  NULL,
  (SELECT id FROM phase3b_ids WHERE key = 'client'),
  NULL,
  (SELECT id FROM public.severities WHERE code = 'high')
);

INSERT INTO phase3b_ids (key, id)
SELECT 'ticket_2', public.create_ticket(
  'Second mapped issue',
  NULL,
  (SELECT id FROM phase3b_ids WHERE key = 'client'),
  NULL,
  (SELECT id FROM public.severities WHERE code = 'low')
);

DO $$
DECLARE
  v_first text;
  v_second text;
BEGIN
  SELECT t.ticket_number INTO v_first
  FROM public.tickets AS t
  WHERE t.id = (SELECT id FROM phase3b_ids WHERE key = 'ticket');

  SELECT t.ticket_number INTO v_second
  FROM public.tickets AS t
  WHERE t.id = (SELECT id FROM phase3b_ids WHERE key = 'ticket_2');

  IF v_first IS NULL OR v_second IS NULL OR v_first = v_second THEN
    RAISE EXCEPTION 'sequential ticket numbers were not unique';
  END IF;

  IF v_first !~ '^IF-[0-9]{4}-[0-9]{6}$' OR v_second !~ '^IF-[0-9]{4}-[0-9]{6}$' THEN
    RAISE EXCEPTION 'ticket number % or % does not match IF-YYYY-000000', v_first, v_second;
  END IF;
END;
$$;

-- 14.3 and 14.5b: CS-2 does not see CS-1's ticket, including with All Tickets allowed.
SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', true);
SELECT set_config(
  'request.jwt.claims',
  '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}',
  true
);

SELECT public.admin_set_user_permission_override(
  '00000000-0000-0000-0000-0000000000c2',
  'tickets.tab.all',
  true
);

DO $$
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000c2', true);
  PERFORM set_config(
    'request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}',
    true
  );

  IF public.can_view_ticket((SELECT id FROM phase3b_ids WHERE key = 'ticket')) THEN
    RAISE EXCEPTION 'cs2 can see a ticket created by cs1';
  END IF;
END;
$$;

-- 14.5: QA sees an assigned ticket, and all tickets only after tickets.tab.all.
DO $$
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000b1', true);
  PERFORM set_config(
    'request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}',
    true
  );

  IF public.can_view_ticket((SELECT id FROM phase3b_ids WHERE key = 'ticket')) THEN
    RAISE EXCEPTION 'qa can see an unassigned ticket without tickets.tab.all';
  END IF;
END;
$$;

SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000c1', true);
SELECT set_config(
  'request.jwt.claims',
  '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}',
  true
);

SELECT public.update_ticket_status_and_assignment(
  (SELECT id FROM phase3b_ids WHERE key = 'ticket'),
  (SELECT id FROM public.ticket_statuses WHERE code = 'assigned_qa'),
  '00000000-0000-0000-0000-0000000000b1'
);

DO $$
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000b1', true);
  PERFORM set_config(
    'request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}',
    true
  );

  IF NOT public.can_view_ticket((SELECT id FROM phase3b_ids WHERE key = 'ticket')) THEN
    RAISE EXCEPTION 'qa cannot see the ticket assigned to them';
  END IF;

  IF public.can_view_ticket((SELECT id FROM phase3b_ids WHERE key = 'ticket_2')) THEN
    RAISE EXCEPTION 'qa can see a ticket that is not assigned to them';
  END IF;
END;
$$;

SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', true);
SELECT set_config(
  'request.jwt.claims',
  '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}',
  true
);

SELECT public.admin_set_user_permission_override(
  '00000000-0000-0000-0000-0000000000b1',
  'tickets.tab.all',
  true
);

DO $$
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000b1', true);
  PERFORM set_config(
    'request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}',
    true
  );

  IF NOT public.can_view_ticket((SELECT id FROM phase3b_ids WHERE key = 'ticket_2')) THEN
    RAISE EXCEPTION 'qa with tickets.tab.all cannot see every ticket';
  END IF;
END;
$$;

-- Any active status is reachable in one call. Closed does not require an assignee.
SELECT public.update_ticket_status_and_assignment(
  (SELECT id FROM phase3b_ids WHERE key = 'ticket_2'),
  (SELECT id FROM public.ticket_statuses WHERE code = 'closed'),
  NULL
);

DO $$
BEGIN
  IF (
    SELECT t.closed_at IS NULL
    FROM public.tickets AS t
    WHERE t.id = (SELECT id FROM phase3b_ids WHERE key = 'ticket_2')
  ) THEN
    RAISE EXCEPTION 'closed_at was not set';
  END IF;
END;
$$;

-- 14.4 QA reopen assigns another active developer.
SELECT public.update_ticket_status_and_assignment(
  (SELECT id FROM phase3b_ids WHERE key = 'ticket'),
  (SELECT id FROM public.ticket_statuses WHERE code = 'assigned_developer'),
  '00000000-0000-0000-0000-0000000000d1'
);

SELECT public.update_ticket_status_and_assignment(
  (SELECT id FROM phase3b_ids WHERE key = 'ticket'),
  (SELECT id FROM public.ticket_statuses WHERE code = 'reopened'),
  '00000000-0000-0000-0000-0000000000d2'
);

DO $$
BEGIN
  IF (
    SELECT t.reopened_count <> 1 OR t.assigned_to <> '00000000-0000-0000-0000-0000000000d2'::uuid
    FROM public.tickets AS t
    WHERE t.id = (SELECT id FROM phase3b_ids WHERE key = 'ticket')
  ) THEN
    RAISE EXCEPTION 'reopen did not assign dev2 or increment reopened_count';
  END IF;

  IF (
    SELECT count(*) <> 1
    FROM public.ticket_assignment_events AS e
    WHERE e.ticket_id = (SELECT id FROM phase3b_ids WHERE key = 'ticket')
      AND e.from_assignee_id = '00000000-0000-0000-0000-0000000000d1'
      AND e.to_assignee_id = '00000000-0000-0000-0000-0000000000d2'
  ) THEN
    RAISE EXCEPTION 'reopen assignment event is missing';
  END IF;
END;
$$;

-- 14.6 Inactive current assignee blocks an assignment-required status until replaced.
SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', true);
SELECT set_config(
  'request.jwt.claims',
  '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}',
  true
);

SELECT public.admin_set_account_status(
  '00000000-0000-0000-0000-0000000000d2',
  'inactive'
);

DO $$
DECLARE
  v_events integer;
  v_assignee uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000b1', true);
  PERFORM set_config(
    'request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}',
    true
  );

  SELECT count(*) INTO v_events
  FROM public.ticket_status_events
  WHERE ticket_id = (SELECT id FROM phase3b_ids WHERE key = 'ticket');

  SELECT assigned_to INTO v_assignee
  FROM public.tickets
  WHERE id = (SELECT id FROM phase3b_ids WHERE key = 'ticket');

  BEGIN
    PERFORM public.update_ticket_status_and_assignment(
      (SELECT id FROM phase3b_ids WHERE key = 'ticket'),
      (SELECT id FROM public.ticket_statuses WHERE code = 'assigned_developer'),
      NULL
    );
    RAISE EXCEPTION 'inactive assignee was accepted';
  EXCEPTION
    WHEN check_violation THEN
      NULL;
  END;

  IF (
    SELECT count(*) <> v_events
    FROM public.ticket_status_events
    WHERE ticket_id = (SELECT id FROM phase3b_ids WHERE key = 'ticket')
  ) OR (
    SELECT assigned_to IS DISTINCT FROM v_assignee
    FROM public.tickets
    WHERE id = (SELECT id FROM phase3b_ids WHERE key = 'ticket')
  ) THEN
    RAISE EXCEPTION 'rejected status change modified the ticket';
  END IF;

  PERFORM public.update_ticket_status_and_assignment(
    (SELECT id FROM phase3b_ids WHERE key = 'ticket'),
    (SELECT id FROM public.ticket_statuses WHERE code = 'assigned_developer'),
    '00000000-0000-0000-0000-0000000000d1'
  );
END;
$$;

-- 14.7 resolved_at is the latest entry and clears on exit.
DO $$
DECLARE
  v_first timestamptz;
  v_second timestamptz;
  v_events integer;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000c1', true);
  PERFORM set_config(
    'request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}',
    true
  );

  PERFORM public.update_ticket_status_and_assignment(
    (SELECT id FROM phase3b_ids WHERE key = 'ticket_2'),
    (SELECT id FROM public.ticket_statuses WHERE code = 'open'),
    NULL
  );
  PERFORM public.update_ticket_status_and_assignment(
    (SELECT id FROM phase3b_ids WHERE key = 'ticket_2'),
    (SELECT id FROM public.ticket_statuses WHERE code = 'resolved'),
    NULL
  );

  SELECT resolved_at INTO v_first
  FROM public.tickets
  WHERE id = (SELECT id FROM phase3b_ids WHERE key = 'ticket_2');

  PERFORM public.update_ticket_status_and_assignment(
    (SELECT id FROM phase3b_ids WHERE key = 'ticket_2'),
    (SELECT id FROM public.ticket_statuses WHERE code = 'open'),
    NULL
  );

  IF (
    SELECT resolved_at IS NOT NULL
    FROM public.tickets
    WHERE id = (SELECT id FROM phase3b_ids WHERE key = 'ticket_2')
  ) THEN
    RAISE EXCEPTION 'resolved_at was not cleared after leaving resolved';
  END IF;

  PERFORM public.update_ticket_status_and_assignment(
    (SELECT id FROM phase3b_ids WHERE key = 'ticket_2'),
    (SELECT id FROM public.ticket_statuses WHERE code = 'resolved'),
    NULL
  );

  SELECT resolved_at INTO v_second
  FROM public.tickets
  WHERE id = (SELECT id FROM phase3b_ids WHERE key = 'ticket_2');

  SELECT count(*) INTO v_events
  FROM public.ticket_status_events AS e
  JOIN public.ticket_statuses AS s ON s.id = e.to_status_id
  WHERE e.ticket_id = (SELECT id FROM phase3b_ids WHERE key = 'ticket_2')
    AND s.code = 'resolved';

  -- pg_catalog.now() is the transaction timestamp, so both entries in this
  -- script share one clock value. Retention is a non-null re-entry, a cleared
  -- exit, and two status events. A backward timestamp is still a failure.
  IF v_first IS NULL OR v_second IS NULL OR v_second < v_first OR v_events < 2 THEN
    RAISE EXCEPTION 'resolved timestamp history was not retained';
  END IF;
END;
$$;

-- Last active admin cannot be removed. A second admin can.
DO $$
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', true);
  PERFORM set_config(
    'request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}',
    true
  );

  PERFORM public.admin_set_account_status(
    '00000000-0000-0000-0000-0000000000a2',
    'inactive'
  );

  BEGIN
    PERFORM public.admin_set_account_status(
      '00000000-0000-0000-0000-0000000000a1',
      'inactive'
    );
    RAISE EXCEPTION 'the last active admin was deactivated';
  EXCEPTION
    WHEN check_violation THEN
      NULL;
  END;

  IF (
    SELECT account_status <> 'active'
    FROM public.profiles
    WHERE id = '00000000-0000-0000-0000-0000000000a1'
  ) THEN
    RAISE EXCEPTION 'last-admin rejection changed the remaining admin';
  END IF;
END;
$$;

-- Comment visibility follows the matching read permission.
DO $$
DECLARE
  v_owner text := current_user;
  v_internal uuid := extensions.gen_random_uuid();
  v_customer uuid := extensions.gen_random_uuid();
  v_ticket uuid;
BEGIN
  SELECT id INTO v_ticket FROM phase3b_ids WHERE key = 'ticket';
  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000c1', true);
  PERFORM set_config(
    'request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}',
    true
  );
  PERFORM set_config('role', 'authenticated', true);

  INSERT INTO public.ticket_comments (id, ticket_id, author_id, visibility, body)
  VALUES
    (v_internal, v_ticket, '00000000-0000-0000-0000-0000000000c1', 'internal', 'internal note'),
    (v_customer, v_ticket, '00000000-0000-0000-0000-0000000000c1', 'customer_facing', 'customer note');

  BEGIN
    INSERT INTO public.ticket_comments (ticket_id, author_id, visibility, body)
    VALUES (
      v_ticket,
      '00000000-0000-0000-0000-0000000000c2',
      'internal',
      'spoofed author'
    );
    RAISE EXCEPTION 'comment insert accepted another author';
  EXCEPTION
    WHEN insufficient_privilege THEN
      NULL;
  END;

  PERFORM set_config('role', v_owner, true);

  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', true);
  PERFORM public.admin_set_user_permission_override(
    '00000000-0000-0000-0000-0000000000b1',
    'comments.customer_facing.read',
    false
  );

  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000b1', true);
  PERFORM set_config(
    'request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}',
    true
  );

  IF NOT public.can_read_comment(v_internal) OR public.can_read_comment(v_customer) THEN
    RAISE EXCEPTION 'comment read permissions were not enforced';
  END IF;
END;
$$;

-- Authenticated cannot insert a ticket, update status_id, or call the allocator.
DO $$
DECLARE
  v_owner text := current_user;
  v_client uuid;
  v_severity uuid;
  v_open uuid;
  v_closed uuid;
  v_ticket uuid;
BEGIN
  SELECT id INTO v_client FROM phase3b_ids WHERE key = 'client';
  SELECT id INTO v_severity FROM public.severities WHERE code = 'low';
  SELECT id INTO v_open FROM public.ticket_statuses WHERE code = 'open';
  SELECT id INTO v_closed FROM public.ticket_statuses WHERE code = 'closed';
  SELECT id INTO v_ticket FROM phase3b_ids WHERE key = 'ticket';

  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000c1', true);
  PERFORM set_config(
    'request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}',
    true
  );
  PERFORM set_config('role', 'authenticated', true);

  BEGIN
    INSERT INTO public.tickets (
      ticket_number, issue_summary, client_id, severity_id, status_id, created_by
    )
    VALUES (
      'IF-DIRECT',
      'direct',
      v_client,
      v_severity,
      v_open,
      '00000000-0000-0000-0000-0000000000c1'
    );
    RAISE EXCEPTION 'direct ticket insert was allowed';
  EXCEPTION
    WHEN insufficient_privilege THEN
      NULL;
  END;

  BEGIN
    UPDATE public.tickets
    SET status_id = v_closed
    WHERE id = v_ticket;
    RAISE EXCEPTION 'direct status update was allowed';
  EXCEPTION
    WHEN insufficient_privilege THEN
      NULL;
  END;

  BEGIN
    PERFORM public.allocate_ticket_number();
    RAISE EXCEPTION 'allocate_ticket_number was executable by authenticated';
  EXCEPTION
    WHEN insufficient_privilege THEN
      NULL;
  END;

  PERFORM set_config('role', v_owner, true);
END;
$$;

-- Seed repeatability: an edited permission and the sequence counter survive the seed predicate.
DO $$
DECLARE
  v_before boolean;
  v_after boolean;
  v_counter bigint;
BEGIN
  UPDATE public.role_permissions AS rp
  SET allowed = false
  FROM public.roles AS r
  JOIN public.permission_definitions AS d ON d.key = 'reports.access'
  WHERE rp.role_id = r.id
    AND r.code = 'admin'
    AND rp.permission_id = d.id
  RETURNING rp.allowed INTO v_before;

  SELECT seq.last_value INTO v_counter
  FROM public.ticket_number_sequences AS seq
  JOIN public.ticket_id_settings AS s ON s.id = seq.settings_id
  WHERE s.is_active
  ORDER BY seq.last_value DESC
  LIMIT 1;

  INSERT INTO public.role_permissions (role_id, permission_id, allowed)
  SELECT r.id, d.id, true
  FROM public.roles AS r
  JOIN public.permission_definitions AS d ON d.key = 'reports.access'
  WHERE r.code = 'admin'
    AND NOT EXISTS (
      SELECT 1
      FROM public.role_permissions AS existing
      WHERE existing.role_id = r.id
        AND existing.permission_id = d.id
    );

  SELECT rp.allowed INTO v_after
  FROM public.role_permissions AS rp
  JOIN public.roles AS r ON r.id = rp.role_id
  JOIN public.permission_definitions AS d ON d.id = rp.permission_id
  WHERE r.code = 'admin'
    AND d.key = 'reports.access';

  IF v_before IS DISTINCT FROM false OR v_after IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'seed predicate overwrote an administrator permission';
  END IF;

  IF (
    SELECT seq.last_value
    FROM public.ticket_number_sequences AS seq
    JOIN public.ticket_id_settings AS s ON s.id = seq.settings_id
    WHERE s.is_active
    ORDER BY seq.last_value DESC
    LIMIT 1
  ) IS DISTINCT FROM v_counter THEN
    RAISE EXCEPTION 'seed predicate changed a sequence counter';
  END IF;
END;
$$;

-- Direct SELECT under authenticated: tab permissions, CS visibility, and invitation onboarding.
DO $$
DECLARE
  v_owner text := current_user;
  v_ticket uuid;
  v_other uuid;
  v_invitation uuid;
  v_qa_role uuid;
  v_dev_role uuid;
  v_seen boolean;
  v_dev uuid := '00000000-0000-0000-0000-0000000000d1';
  v_qa uuid := '00000000-0000-0000-0000-0000000000b1';
  v_cs1 uuid := '00000000-0000-0000-0000-0000000000c1';
  v_cs2 uuid := '00000000-0000-0000-0000-0000000000c2';
  v_admin uuid := '00000000-0000-0000-0000-0000000000a1';
  v_invitee uuid := '00000000-0000-0000-0000-0000000000e1';
BEGIN
  SELECT id INTO v_ticket FROM phase3b_ids WHERE key = 'ticket';
  SELECT id INTO v_other FROM phase3b_ids WHERE key = 'ticket_2';
  SELECT id INTO v_qa_role FROM public.roles WHERE code = 'qa';
  SELECT id INTO v_dev_role FROM public.roles WHERE code = 'developer';

  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_admin::text, 'role', 'authenticated')::text,
    true
  );
  PERFORM public.reassign_ticket(v_ticket, v_dev);
  PERFORM public.reassign_ticket(v_other, v_qa);

  PERFORM public.admin_set_user_permission_override(v_dev, 'tickets.view', true);
  PERFORM public.admin_set_user_permission_override(v_dev, 'tickets.tab.my', true);
  PERFORM public.admin_set_user_permission_override(v_dev, 'tickets.tab.all', false);
  PERFORM public.admin_set_user_permission_override(v_qa, 'tickets.view', true);
  PERFORM public.admin_set_user_permission_override(v_qa, 'tickets.tab.my', true);
  PERFORM public.admin_set_user_permission_override(v_qa, 'tickets.tab.all', false);

  PERFORM set_config('request.jwt.claim.sub', v_dev::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_dev::text, 'role', 'authenticated')::text,
    true
  );
  PERFORM set_config('role', 'authenticated', true);
  SELECT EXISTS (SELECT 1 FROM public.tickets WHERE id = v_ticket) INTO v_seen;
  IF NOT v_seen THEN
    RAISE EXCEPTION 'developer with tickets.tab.my cannot select an assigned ticket';
  END IF;
  SELECT EXISTS (SELECT 1 FROM public.tickets WHERE id = v_other) INTO v_seen;
  IF v_seen THEN
    RAISE EXCEPTION 'developer with only tickets.tab.my can select another ticket';
  END IF;
  PERFORM set_config('role', v_owner, true);

  PERFORM set_config('request.jwt.claim.sub', v_qa::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_qa::text, 'role', 'authenticated')::text,
    true
  );
  PERFORM set_config('role', 'authenticated', true);
  SELECT EXISTS (SELECT 1 FROM public.tickets WHERE id = v_other) INTO v_seen;
  IF NOT v_seen THEN
    RAISE EXCEPTION 'qa with tickets.tab.my cannot select an assigned ticket';
  END IF;
  SELECT EXISTS (SELECT 1 FROM public.tickets WHERE id = v_ticket) INTO v_seen;
  IF v_seen THEN
    RAISE EXCEPTION 'qa with only tickets.tab.my can select another ticket';
  END IF;
  PERFORM set_config('role', v_owner, true);

  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_admin::text, 'role', 'authenticated')::text,
    true
  );
  PERFORM public.admin_set_user_permission_override(v_dev, 'tickets.tab.my', false);
  PERFORM public.admin_set_user_permission_override(v_qa, 'tickets.tab.my', false);

  PERFORM set_config('request.jwt.claim.sub', v_dev::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_dev::text, 'role', 'authenticated')::text,
    true
  );
  PERFORM set_config('role', 'authenticated', true);
  IF EXISTS (SELECT 1 FROM public.tickets WHERE id IN (v_ticket, v_other)) THEN
    RAISE EXCEPTION 'developer with both tab permissions denied can still select tickets';
  END IF;
  PERFORM set_config('role', v_owner, true);

  PERFORM set_config('request.jwt.claim.sub', v_qa::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_qa::text, 'role', 'authenticated')::text,
    true
  );
  PERFORM set_config('role', 'authenticated', true);
  IF EXISTS (SELECT 1 FROM public.tickets WHERE id IN (v_ticket, v_other)) THEN
    RAISE EXCEPTION 'qa with both tab permissions denied can still select tickets';
  END IF;
  PERFORM set_config('role', v_owner, true);

  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_admin::text, 'role', 'authenticated')::text,
    true
  );
  PERFORM public.admin_set_user_permission_override(v_dev, 'tickets.tab.all', true);
  PERFORM public.admin_set_user_permission_override(v_qa, 'tickets.tab.all', true);

  PERFORM set_config('request.jwt.claim.sub', v_dev::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_dev::text, 'role', 'authenticated')::text,
    true
  );
  PERFORM set_config('role', 'authenticated', true);
  IF (
    SELECT count(*) FROM public.tickets WHERE id IN (v_ticket, v_other)
  ) <> 2 THEN
    RAISE EXCEPTION 'developer with only tickets.tab.all cannot select every ticket';
  END IF;
  PERFORM set_config('role', v_owner, true);

  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_admin::text, 'role', 'authenticated')::text,
    true
  );
  PERFORM public.admin_set_user_permission_override(v_dev, 'tickets.tab.my', true);
  PERFORM public.admin_set_user_permission_override(v_qa, 'tickets.tab.my', true);

  PERFORM set_config('request.jwt.claim.sub', v_qa::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_qa::text, 'role', 'authenticated')::text,
    true
  );
  PERFORM set_config('role', 'authenticated', true);
  IF (
    SELECT count(*) FROM public.tickets WHERE id IN (v_ticket, v_other)
  ) <> 2 THEN
    RAISE EXCEPTION 'qa with both tab permissions cannot select every ticket';
  END IF;
  PERFORM set_config('role', v_owner, true);

  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_admin::text, 'role', 'authenticated')::text,
    true
  );
  PERFORM public.admin_set_user_permission_override(v_dev, 'tickets.view', false);

  PERFORM set_config('request.jwt.claim.sub', v_dev::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_dev::text, 'role', 'authenticated')::text,
    true
  );
  PERFORM set_config('role', 'authenticated', true);
  IF EXISTS (SELECT 1 FROM public.tickets WHERE id IN (v_ticket, v_other)) THEN
    RAISE EXCEPTION 'a denied tickets.view permission was bypassed by a direct select';
  END IF;
  PERFORM set_config('role', v_owner, true);

  PERFORM set_config('request.jwt.claim.sub', v_cs2::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_cs2::text, 'role', 'authenticated')::text,
    true
  );
  PERFORM set_config('role', 'authenticated', true);
  IF EXISTS (SELECT 1 FROM public.tickets WHERE id = v_ticket) THEN
    RAISE EXCEPTION 'cs2 can select a ticket created by cs1';
  END IF;
  PERFORM set_config('role', v_owner, true);

  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_admin::text, 'role', 'authenticated')::text,
    true
  );
  PERFORM public.admin_set_user_permission_override(v_cs1, 'tickets.tab.my', false);
  PERFORM public.admin_set_user_permission_override(v_cs1, 'tickets.tab.all', false);
  PERFORM public.admin_set_user_permission_override(v_cs2, 'tickets.tab.all', true);

  PERFORM set_config('request.jwt.claim.sub', v_cs1::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_cs1::text, 'role', 'authenticated')::text,
    true
  );
  PERFORM set_config('role', 'authenticated', true);
  IF NOT EXISTS (SELECT 1 FROM public.tickets WHERE id = v_ticket) THEN
    RAISE EXCEPTION 'cs creator lost visibility when tab permissions were denied';
  END IF;
  PERFORM set_config('role', v_owner, true);

  PERFORM set_config('request.jwt.claim.sub', v_cs2::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_cs2::text, 'role', 'authenticated')::text,
    true
  );
  PERFORM set_config('role', 'authenticated', true);
  IF EXISTS (SELECT 1 FROM public.tickets WHERE id = v_ticket) THEN
    RAISE EXCEPTION 'tickets.tab.all expanded cs visibility';
  END IF;
  PERFORM set_config('role', v_owner, true);

  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_admin::text, 'role', 'authenticated')::text,
    true
  );
  PERFORM public.admin_set_user_permission_override(v_admin, 'tickets.tab.my', false);
  PERFORM public.admin_set_user_permission_override(v_admin, 'tickets.tab.all', false);
  PERFORM set_config('role', 'authenticated', true);
  IF (
    SELECT count(*) FROM public.tickets WHERE id IN (v_ticket, v_other)
  ) <> 2 THEN
    RAISE EXCEPTION 'admin with tickets.view cannot select tickets without tab permissions';
  END IF;
  PERFORM set_config('role', v_owner, true);

  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_admin::text, 'role', 'authenticated')::text,
    true
  );
  v_invitation := public.admin_create_invitation(
    'invitee.phase3b@example.com',
    'Invitee',
    v_qa_role,
    'inactive',
    NULL,
    '[{"key":"tickets.tab.all","allowed":true}]'::jsonb
  );

  BEGIN
    PERFORM public.admin_provision_profile(
      v_invitee,
      'invitee.phase3b@example.com',
      'Invitee',
      v_dev_role,
      'inactive',
      v_invitation
    );
    RAISE EXCEPTION 'invitation accepted a different role';
  EXCEPTION
    WHEN check_violation THEN
      NULL;
  END;

  BEGIN
    PERFORM public.admin_provision_profile(
      v_invitee,
      'invitee.phase3b@example.com',
      'Invitee',
      v_qa_role,
      'active',
      v_invitation
    );
    RAISE EXCEPTION 'invitation activated an inactive account';
  EXCEPTION
    WHEN check_violation THEN
      NULL;
  END;

  IF EXISTS (SELECT 1 FROM public.profiles WHERE id = v_invitee)
    OR (
      SELECT invite_status <> 'invite_sent'
      FROM public.invitations
      WHERE id = v_invitation
    )
    OR NOT EXISTS (
      SELECT 1
      FROM public.invitation_permission_overrides AS o
      JOIN public.permission_definitions AS d ON d.id = o.permission_id
      WHERE o.invitation_id = v_invitation
        AND d.key = 'tickets.tab.all'
        AND o.allowed
    ) THEN
    RAISE EXCEPTION 'rejected invitation provisioning was not rolled back';
  END IF;

  PERFORM public.admin_provision_profile(
    v_invitee,
    'invitee.phase3b@example.com',
    'Invitee',
    v_qa_role,
    'inactive',
    v_invitation
  );

  IF (
    SELECT account_status IS DISTINCT FROM 'inactive'
    FROM public.profiles
    WHERE id = v_invitee
  ) OR (
    SELECT invite_status IS DISTINCT FROM 'onboarded' OR profile_id IS DISTINCT FROM v_invitee
    FROM public.invitations
    WHERE id = v_invitation
  ) OR NOT EXISTS (
    SELECT 1
    FROM public.user_permission_overrides AS o
    JOIN public.permission_definitions AS d ON d.id = o.permission_id
    WHERE o.user_id = v_invitee
      AND d.key = 'tickets.tab.all'
      AND o.allowed
  ) THEN
    RAISE EXCEPTION 'matching invitation did not onboard the inactive profile and overrides';
  END IF;
END;
$$;

ROLLBACK;

-- Concurrent numbering needs two sessions because this script holds one transaction.
-- After review, open two SQL sessions, create two tickets for the same mapped client
-- at the same time, and confirm the numbers differ by one. This file does not do that,
-- because a second connection would persist rows outside this rollback.
