-- Phase 3B: ticket creation, numbering, and atomic status/assignment updates.
-- allocate_ticket_number() is internal. EXECUTE is revoked from client roles later.

CREATE OR REPLACE FUNCTION public.allocate_ticket_number()
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_settings public.ticket_id_settings%ROWTYPE;
  v_scope text;
  v_value bigint;
  v_year text;
  v_sequence text;
  v_number text;
BEGIN
  SELECT s.*
    INTO v_settings
  FROM public.ticket_id_settings AS s
  WHERE s.is_active
  ORDER BY s.updated_at DESC
  LIMIT 1
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'ticket id settings are not configured'
      USING ERRCODE = 'check_violation';
  END IF;

  IF v_settings.include_year AND v_settings.reset_sequence_each_year THEN
    v_scope := to_char(pg_catalog.now(), v_settings.year_format);
  ELSE
    v_scope := 'global';
  END IF;

  INSERT INTO public.ticket_number_sequences AS seq (
    id,
    settings_id,
    scope_key,
    last_value
  )
  VALUES (
    extensions.gen_random_uuid(),
    v_settings.id,
    v_scope,
    1
  )
  ON CONFLICT (settings_id, scope_key)
  DO UPDATE SET last_value = seq.last_value + 1
  RETURNING last_value INTO v_value;

  v_year := CASE
    WHEN v_settings.include_year THEN to_char(pg_catalog.now(), v_settings.year_format)
    ELSE ''
  END;
  v_sequence := lpad(v_value::text, v_settings.sequence_padding, '0');
  v_number := v_settings.format_template;
  v_number := replace(v_number, '{prefix}', v_settings.prefix);
  v_number := replace(v_number, '{sep}', v_settings.separator);
  v_number := replace(v_number, '{year}', v_year);
  v_number := replace(v_number, '{sequence}', v_sequence);

  RETURN v_number;
END;
$$;

REVOKE ALL ON FUNCTION public.allocate_ticket_number() FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.create_ticket(
  p_issue_summary text,
  p_description text,
  p_client_id uuid,
  p_service_id uuid,
  p_severity_id uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_profile public.profiles%ROWTYPE;
  v_role_code text;
  v_status_id uuid;
  v_ticket_id uuid;
  v_number text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT p.*
    INTO v_profile
  FROM public.profiles AS p
  WHERE p.id = auth.uid()
    AND p.account_status = 'active';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'active profile required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF NOT public.has_permission('tickets.create') THEN
    RAISE EXCEPTION 'tickets.create is required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT r.code
    INTO v_role_code
  FROM public.roles AS r
  WHERE r.id = v_profile.role_id;

  IF v_role_code = 'cs' AND NOT EXISTS (
    SELECT 1
    FROM public.client_cs_users AS m
    WHERE m.client_id = p_client_id
      AND m.user_id = auth.uid()
  ) THEN
    RAISE EXCEPTION 'cs user is not mapped to the client'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF p_issue_summary IS NULL OR btrim(p_issue_summary) = '' THEN
    RAISE EXCEPTION 'issue summary is required' USING ERRCODE = 'check_violation';
  END IF;

  IF p_severity_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.severities AS s WHERE s.id = p_severity_id AND s.is_active
  ) THEN
    RAISE EXCEPTION 'active severity is required' USING ERRCODE = 'check_violation';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.clients AS c WHERE c.id = p_client_id AND c.is_active
  ) THEN
    RAISE EXCEPTION 'active client is required' USING ERRCODE = 'check_violation';
  END IF;

  IF p_service_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.services AS s WHERE s.id = p_service_id AND s.is_active
  ) THEN
    RAISE EXCEPTION 'active service is required' USING ERRCODE = 'check_violation';
  END IF;

  SELECT s.id
    INTO v_status_id
  FROM public.ticket_statuses AS s
  WHERE s.code = 'open'
    AND s.is_active;

  IF v_status_id IS NULL THEN
    RAISE EXCEPTION 'open status is not available' USING ERRCODE = 'check_violation';
  END IF;

  v_number := public.allocate_ticket_number();
  v_ticket_id := extensions.gen_random_uuid();

  INSERT INTO public.tickets (
    id,
    ticket_number,
    issue_summary,
    description,
    client_id,
    service_id,
    severity_id,
    status_id,
    created_by
  )
  VALUES (
    v_ticket_id,
    v_number,
    btrim(p_issue_summary),
    NULLIF(btrim(COALESCE(p_description, '')), ''),
    p_client_id,
    p_service_id,
    p_severity_id,
    v_status_id,
    auth.uid()
  );

  INSERT INTO public.ticket_status_events (
    ticket_id,
    actor_id,
    from_status_id,
    to_status_id
  )
  VALUES (v_ticket_id, auth.uid(), NULL, v_status_id);

  RETURN v_ticket_id;
END;
$$;

REVOKE ALL ON FUNCTION public.create_ticket(text, text, uuid, uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.update_ticket_status_and_assignment(
  p_ticket_id uuid,
  p_status_id uuid,
  p_assigned_to uuid DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_ticket public.tickets%ROWTYPE;
  v_status public.ticket_statuses%ROWTYPE;
  v_assignee uuid;
  v_assignee_status text;
  v_assignee_role uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles AS p
    WHERE p.id = auth.uid() AND p.account_status = 'active'
  ) THEN
    RAISE EXCEPTION 'active profile required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF NOT public.has_permission('tickets.change_status')
    OR NOT public.can_view_ticket(p_ticket_id) THEN
    RAISE EXCEPTION 'status change is not allowed' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT t.*
    INTO v_ticket
  FROM public.tickets AS t
  WHERE t.id = p_ticket_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'ticket not found' USING ERRCODE = 'no_data_found';
  END IF;

  SELECT s.*
    INTO v_status
  FROM public.ticket_statuses AS s
  WHERE s.id = p_status_id
    AND s.is_active;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'active status is required' USING ERRCODE = 'check_violation';
  END IF;

  v_assignee := COALESCE(p_assigned_to, v_ticket.assigned_to);

  IF p_assigned_to IS NOT NULL
    AND p_assigned_to IS DISTINCT FROM v_ticket.assigned_to THEN
    IF NOT public.has_permission('tickets.assign') THEN
      RAISE EXCEPTION 'tickets.assign is required' USING ERRCODE = 'insufficient_privilege';
    END IF;

    SELECT p.account_status
      INTO v_assignee_status
    FROM public.profiles AS p
    WHERE p.id = p_assigned_to;

    IF v_assignee_status IS DISTINCT FROM 'active' THEN
      RAISE EXCEPTION 'assignee must be an active user' USING ERRCODE = 'check_violation';
    END IF;
  END IF;

  IF v_status.requires_assignee THEN
    IF v_assignee IS NULL THEN
      RAISE EXCEPTION 'an active assignee is required' USING ERRCODE = 'check_violation';
    END IF;

    SELECT p.account_status, p.role_id
      INTO v_assignee_status, v_assignee_role
    FROM public.profiles AS p
    WHERE p.id = v_assignee;

    IF v_assignee_status IS DISTINCT FROM 'active' THEN
      RAISE EXCEPTION 'assignee must be an active user' USING ERRCODE = 'check_violation';
    END IF;

    IF v_status.assignee_role_id IS NOT NULL
      AND v_assignee_role IS DISTINCT FROM v_status.assignee_role_id THEN
      RAISE EXCEPTION 'assignee role does not match the status'
        USING ERRCODE = 'check_violation';
    END IF;
  END IF;

  UPDATE public.tickets AS t
  SET
    status_id = v_status.id,
    assigned_to = v_assignee,
    updated_at = pg_catalog.now(),
    first_assigned_at = CASE
      WHEN t.first_assigned_at IS NULL AND v_assignee IS NOT NULL THEN pg_catalog.now()
      ELSE t.first_assigned_at
    END,
    resolved_at = CASE
      WHEN t.status_id IS NOT DISTINCT FROM v_status.id THEN t.resolved_at
      WHEN v_status.code = 'resolved' THEN pg_catalog.now()
      ELSE NULL
    END,
    closed_at = CASE
      WHEN t.status_id IS NOT DISTINCT FROM v_status.id THEN t.closed_at
      WHEN v_status.code = 'closed' THEN pg_catalog.now()
      ELSE NULL
    END,
    reopened_count = CASE
      WHEN t.status_id IS DISTINCT FROM v_status.id AND v_status.code = 'reopened'
        THEN t.reopened_count + 1
      ELSE t.reopened_count
    END
  WHERE t.id = v_ticket.id;

  IF v_ticket.status_id IS DISTINCT FROM v_status.id THEN
    INSERT INTO public.ticket_status_events (
      ticket_id, actor_id, from_status_id, to_status_id
    )
    VALUES (v_ticket.id, auth.uid(), v_ticket.status_id, v_status.id);
  END IF;

  IF v_ticket.assigned_to IS DISTINCT FROM v_assignee THEN
    INSERT INTO public.ticket_assignment_events (
      ticket_id, actor_id, from_assignee_id, to_assignee_id
    )
    VALUES (v_ticket.id, auth.uid(), v_ticket.assigned_to, v_assignee);
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.update_ticket_status_and_assignment(uuid, uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.reassign_ticket(
  p_ticket_id uuid,
  p_assigned_to uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_ticket public.tickets%ROWTYPE;
  v_status public.ticket_statuses%ROWTYPE;
  v_assignee_status text;
  v_assignee_role uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles AS p
    WHERE p.id = auth.uid() AND p.account_status = 'active'
  ) THEN
    RAISE EXCEPTION 'active profile required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF NOT public.has_permission('tickets.reassign')
    OR NOT public.can_view_ticket(p_ticket_id) THEN
    RAISE EXCEPTION 'reassignment is not allowed' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT t.*
    INTO v_ticket
  FROM public.tickets AS t
  WHERE t.id = p_ticket_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'ticket not found' USING ERRCODE = 'no_data_found';
  END IF;

  SELECT s.*
    INTO v_status
  FROM public.ticket_statuses AS s
  WHERE s.id = v_ticket.status_id;

  SELECT p.account_status, p.role_id
    INTO v_assignee_status, v_assignee_role
  FROM public.profiles AS p
  WHERE p.id = p_assigned_to;

  IF v_assignee_status IS DISTINCT FROM 'active' THEN
    RAISE EXCEPTION 'assignee must be an active user' USING ERRCODE = 'check_violation';
  END IF;

  IF v_status.requires_assignee
    AND v_status.assignee_role_id IS NOT NULL
    AND v_assignee_role IS DISTINCT FROM v_status.assignee_role_id THEN
    RAISE EXCEPTION 'assignee role does not match the status'
      USING ERRCODE = 'check_violation';
  END IF;

  IF v_ticket.assigned_to IS NOT DISTINCT FROM p_assigned_to THEN
    RETURN;
  END IF;

  UPDATE public.tickets AS t
  SET
    assigned_to = p_assigned_to,
    updated_at = pg_catalog.now(),
    first_assigned_at = CASE
      WHEN t.first_assigned_at IS NULL THEN pg_catalog.now()
      ELSE t.first_assigned_at
    END
  WHERE t.id = v_ticket.id;

  INSERT INTO public.ticket_assignment_events (
    ticket_id, actor_id, from_assignee_id, to_assignee_id
  )
  VALUES (v_ticket.id, auth.uid(), v_ticket.assigned_to, p_assigned_to);
END;
$$;

REVOKE ALL ON FUNCTION public.reassign_ticket(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;
