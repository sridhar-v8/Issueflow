-- Read-only privilege and policy checks. Run after the migrations, as the migration owner.
-- This script raises an exception when a required control is missing.
-- It does not modify data.

DO $$
DECLARE
  v_count integer;
BEGIN
  SELECT count(*) INTO v_count
  FROM information_schema.role_table_grants
  WHERE table_schema = 'public'
    AND grantee IN ('anon', 'PUBLIC', 'service_role')
    AND table_name IN (
      'roles', 'profiles', 'permission_definitions', 'role_permissions',
      'user_permission_overrides', 'invitations', 'invitation_permission_overrides',
      'clients', 'client_cs_users', 'services', 'severities', 'ticket_statuses',
      'ticket_id_settings', 'ticket_number_sequences', 'tickets', 'ticket_comments',
      'ticket_status_events', 'ticket_assignment_events', 'ticket_field_change_events',
      'user_admin_events', 'user_role_change_events', 'role_permission_change_events',
      'user_permission_override_change_events'
    );

  IF v_count <> 0 THEN
    RAISE EXCEPTION 'anon, PUBLIC, or service_role still has a table privilege';
  END IF;

  SELECT count(*) INTO v_count
  FROM information_schema.column_privileges
  WHERE table_schema = 'public'
    AND grantee IN ('anon', 'PUBLIC', 'service_role')
    AND table_name IN (
      'roles', 'profiles', 'permission_definitions', 'role_permissions',
      'user_permission_overrides', 'invitations', 'invitation_permission_overrides',
      'clients', 'client_cs_users', 'services', 'severities', 'ticket_statuses',
      'ticket_id_settings', 'ticket_number_sequences', 'tickets', 'ticket_comments',
      'ticket_status_events', 'ticket_assignment_events', 'ticket_field_change_events',
      'user_admin_events', 'user_role_change_events', 'role_permission_change_events',
      'user_permission_override_change_events'
    );

  IF v_count <> 0 THEN
    RAISE EXCEPTION 'anon, PUBLIC, or service_role still has a column privilege';
  END IF;

  SELECT count(*) INTO v_count
  FROM (
    SELECT table_name
    FROM information_schema.role_table_grants
    WHERE table_schema = 'public'
      AND grantee = 'authenticated'
      AND privilege_type = 'SELECT'
      AND table_name IN (
        'roles', 'profiles', 'permission_definitions', 'role_permissions',
        'user_permission_overrides', 'invitations', 'invitation_permission_overrides',
        'clients', 'client_cs_users', 'services', 'severities', 'ticket_statuses',
        'ticket_id_settings', 'tickets', 'ticket_comments',
        'ticket_status_events', 'ticket_assignment_events', 'ticket_field_change_events',
        'user_admin_events', 'user_role_change_events', 'role_permission_change_events',
        'user_permission_override_change_events'
      )
    GROUP BY table_name
  ) AS granted;

  IF v_count <> 22 THEN
    RAISE EXCEPTION 'authenticated is missing SELECT on an approved table';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM information_schema.role_table_grants
    WHERE table_schema = 'public'
      AND grantee = 'authenticated'
      AND table_name = 'ticket_number_sequences'
  ) THEN
    RAISE EXCEPTION 'authenticated can access ticket_number_sequences';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM information_schema.role_table_grants
    WHERE table_schema = 'public'
      AND grantee = 'authenticated'
      AND privilege_type = 'INSERT'
      AND table_name IS DISTINCT FROM 'ticket_comments'
  ) OR NOT EXISTS (
    SELECT 1
    FROM information_schema.role_table_grants
    WHERE table_schema = 'public'
      AND grantee = 'authenticated'
      AND table_name = 'ticket_comments'
      AND privilege_type = 'INSERT'
  ) THEN
    RAISE EXCEPTION 'authenticated insert privileges are not limited to ticket_comments';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM information_schema.role_table_grants
    WHERE table_schema = 'public'
      AND grantee = 'authenticated'
      AND privilege_type IN ('UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER')
  ) THEN
    RAISE EXCEPTION 'authenticated has a table privilege beyond SELECT and comment INSERT';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM information_schema.column_privileges
    WHERE table_schema = 'public'
      AND table_name = 'tickets'
      AND grantee = 'authenticated'
      AND privilege_type = 'UPDATE'
      AND column_name IN (
        'id', 'ticket_number', 'status_id', 'assigned_to', 'created_by',
        'created_at', 'updated_at', 'closed_at', 'resolved_at',
        'first_assigned_at', 'reopened_count'
      )
  ) OR (
    SELECT count(*)
    FROM information_schema.column_privileges
    WHERE table_schema = 'public'
      AND table_name = 'tickets'
      AND grantee = 'authenticated'
      AND privilege_type = 'UPDATE'
      AND column_name IN (
        'issue_summary', 'description', 'client_id', 'service_id', 'severity_id'
      )
  ) <> 5 THEN
    RAISE EXCEPTION 'authenticated ticket column update privileges are wrong';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM information_schema.column_privileges
    WHERE table_schema = 'public'
      AND grantee = 'authenticated'
      AND privilege_type = 'UPDATE'
      AND table_name IS DISTINCT FROM 'tickets'
  ) THEN
    RAISE EXCEPTION 'authenticated can update a column outside tickets';
  END IF;

  -- Supabase installs public.rls_auto_enable() as the ensure_rls event trigger.
  -- Event-trigger functions are platform-managed. Row triggers are not in pg_event_trigger.
  SELECT count(*) INTO v_count
  FROM pg_proc AS p
  JOIN pg_namespace AS n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public'
    AND p.prosecdef
    AND NOT EXISTS (
      SELECT 1 FROM pg_event_trigger AS e WHERE e.evtfoid = p.oid
    )
    AND NOT EXISTS (
      SELECT 1
      FROM unnest(COALESCE(p.proconfig, ARRAY[]::text[])) AS cfg
      WHERE cfg IN ('search_path=', 'search_path=""')
    );

  IF v_count <> 0 THEN
    RAISE EXCEPTION 'a security definer function does not set an empty search_path';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'ticket_comments'
      AND policyname = 'ticket_comments_insert'
      AND with_check ILIKE '%author_id = auth.uid()%'
      AND with_check ILIKE '%can_create_comment%'
  ) THEN
    RAISE EXCEPTION 'comment insert policy is missing required checks';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.roles WHERE code IN ('admin', 'cs', 'qa', 'developer')
    HAVING count(*) = 4
  ) THEN
    RAISE EXCEPTION 'role seed is incomplete';
  END IF;

  IF (
    SELECT count(*)
    FROM pg_class AS c
    JOIN pg_namespace AS n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind = 'r'
      AND c.relname IN (
        'roles', 'profiles', 'permission_definitions', 'role_permissions',
        'user_permission_overrides', 'invitations', 'invitation_permission_overrides',
        'clients', 'client_cs_users', 'services', 'severities', 'ticket_statuses',
        'ticket_id_settings', 'ticket_number_sequences', 'tickets', 'ticket_comments',
        'ticket_status_events', 'ticket_assignment_events', 'ticket_field_change_events',
        'user_admin_events', 'user_role_change_events', 'role_permission_change_events',
        'user_permission_override_change_events'
      )
  ) <> 23 THEN
    RAISE EXCEPTION 'application table count is not 23';
  END IF;

  IF (
    SELECT count(*)
    FROM pg_policies
    WHERE schemaname = 'public'
      AND policyname IN (
        'roles_select', 'profiles_select', 'permission_definitions_select',
        'role_permissions_select', 'user_permission_overrides_select',
        'invitations_select', 'invitation_permission_overrides_select',
        'clients_select', 'client_cs_users_select', 'services_select',
        'severities_select', 'ticket_statuses_select', 'ticket_id_settings_select',
        'tickets_select', 'tickets_update', 'ticket_comments_select',
        'ticket_comments_insert', 'ticket_status_events_select',
        'ticket_assignment_events_select', 'ticket_field_change_events_select',
        'user_admin_events_select', 'user_role_change_events_select',
        'role_permission_change_events_select',
        'user_permission_override_change_events_select'
      )
  ) <> 24 THEN
    RAISE EXCEPTION 'policy count is not 24';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.ticket_statuses AS s
    LEFT JOIN public.roles AS r ON r.id = s.assignee_role_id
    WHERE (s.code IN ('open', 'fixed', 'resolved', 'closed') AND s.requires_assignee)
      OR (s.code = 'assigned_qa' AND (NOT s.requires_assignee OR r.code IS DISTINCT FROM 'qa'))
      OR (
        s.code IN ('assigned_developer', 'reopened')
        AND (NOT s.requires_assignee OR r.code IS DISTINCT FROM 'developer')
      )
  ) THEN
    RAISE EXCEPTION 'status assignee seed does not match the approved rules';
  END IF;

  -- Function identity is schema, name, and argument types. Overloads are separate OIDs.
  -- A null proacl still grants PUBLIC, so acldefault is expanded before the check.
  IF EXISTS (
    SELECT 1
    FROM pg_proc AS p
    JOIN pg_namespace AS n ON n.oid = p.pronamespace
    CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) AS x
    LEFT JOIN pg_roles AS r ON r.oid = x.grantee
    WHERE n.nspname = 'public'
      AND p.prosecdef
      AND NOT EXISTS (
        SELECT 1 FROM pg_event_trigger AS e WHERE e.evtfoid = p.oid
      )
      AND x.privilege_type = 'EXECUTE'
      AND (x.grantee = 0 OR r.rolname IN ('anon', 'service_role'))
  ) THEN
    RAISE EXCEPTION 'PUBLIC, anon, or service_role can execute a public security definer function';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM (
      VALUES
        ('public.current_profile()'),
        ('public.has_permission(p_key text)'),
        ('public.can_view_ticket(p_ticket_id uuid)'),
        ('public.can_read_comment(p_comment_id uuid)'),
        ('public.can_create_comment(p_ticket_id uuid, p_visibility text)'),
        ('public.create_ticket(p_issue_summary text, p_description text, p_client_id uuid, p_service_id uuid, p_severity_id uuid)'),
        ('public.update_ticket_status_and_assignment(p_ticket_id uuid, p_status_id uuid, p_assigned_to uuid)'),
        ('public.reassign_ticket(p_ticket_id uuid, p_assigned_to uuid)'),
        ('public.admin_provision_profile(p_user_id uuid, p_email text, p_full_name text, p_role_id uuid, p_account_status text, p_invitation_id uuid)'),
        ('public.admin_create_invitation(p_email text, p_full_name text, p_role_id uuid, p_intended_account_status text, p_expires_at timestamp with time zone, p_overrides jsonb)'),
        ('public.admin_set_invitation_status(p_invitation_id uuid, p_invite_status text)'),
        ('public.admin_set_user_role(p_user_id uuid, p_role_id uuid)'),
        ('public.admin_set_account_status(p_user_id uuid, p_account_status text)'),
        ('public.admin_set_role_permission(p_role_id uuid, p_permission_key text, p_allowed boolean)'),
        ('public.admin_set_user_permission_override(p_user_id uuid, p_permission_key text, p_allowed boolean)'),
        ('public.admin_upsert_master_data(p_entity text, p_payload jsonb)')
    ) AS approved(identity)
    WHERE NOT EXISTS (
      SELECT 1
      FROM pg_proc AS p
      JOIN pg_namespace AS n ON n.oid = p.pronamespace
      WHERE n.nspname = 'public'
        AND p.prosecdef
        AND format(
          '%s.%s(%s)',
          n.nspname,
          p.proname,
          pg_get_function_identity_arguments(p.oid)
        ) = approved.identity
    )
  ) THEN
    RAISE EXCEPTION 'an approved security definer signature is missing';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM (
      VALUES
        ('public.current_profile()'),
        ('public.has_permission(p_key text)'),
        ('public.can_view_ticket(p_ticket_id uuid)'),
        ('public.can_read_comment(p_comment_id uuid)'),
        ('public.can_create_comment(p_ticket_id uuid, p_visibility text)'),
        ('public.create_ticket(p_issue_summary text, p_description text, p_client_id uuid, p_service_id uuid, p_severity_id uuid)'),
        ('public.update_ticket_status_and_assignment(p_ticket_id uuid, p_status_id uuid, p_assigned_to uuid)'),
        ('public.reassign_ticket(p_ticket_id uuid, p_assigned_to uuid)'),
        ('public.admin_provision_profile(p_user_id uuid, p_email text, p_full_name text, p_role_id uuid, p_account_status text, p_invitation_id uuid)'),
        ('public.admin_create_invitation(p_email text, p_full_name text, p_role_id uuid, p_intended_account_status text, p_expires_at timestamp with time zone, p_overrides jsonb)'),
        ('public.admin_set_invitation_status(p_invitation_id uuid, p_invite_status text)'),
        ('public.admin_set_user_role(p_user_id uuid, p_role_id uuid)'),
        ('public.admin_set_account_status(p_user_id uuid, p_account_status text)'),
        ('public.admin_set_role_permission(p_role_id uuid, p_permission_key text, p_allowed boolean)'),
        ('public.admin_set_user_permission_override(p_user_id uuid, p_permission_key text, p_allowed boolean)'),
        ('public.admin_upsert_master_data(p_entity text, p_payload jsonb)')
    ) AS approved(identity)
    JOIN pg_proc AS p ON true
    JOIN pg_namespace AS n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.prosecdef
      AND format(
        '%s.%s(%s)',
        n.nspname,
        p.proname,
        pg_get_function_identity_arguments(p.oid)
      ) = approved.identity
      AND NOT EXISTS (
        SELECT 1
        FROM aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) AS x
        JOIN pg_roles AS r ON r.oid = x.grantee
        WHERE r.rolname = 'authenticated'
          AND x.privilege_type = 'EXECUTE'
      )
  ) THEN
    RAISE EXCEPTION 'an approved security definer signature is not executable by authenticated';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM pg_proc AS p
    JOIN pg_namespace AS n ON n.oid = p.pronamespace
    CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) AS x
    LEFT JOIN pg_roles AS r ON r.oid = x.grantee
    WHERE n.nspname = 'public'
      AND p.prosecdef
      AND NOT EXISTS (
        SELECT 1 FROM pg_event_trigger AS e WHERE e.evtfoid = p.oid
      )
      AND x.privilege_type = 'EXECUTE'
      AND (x.grantee = 0 OR r.rolname = 'authenticated')
      AND format(
        '%s.%s(%s)',
        n.nspname,
        p.proname,
        pg_get_function_identity_arguments(p.oid)
      ) NOT IN (
        'public.current_profile()',
        'public.has_permission(p_key text)',
        'public.can_view_ticket(p_ticket_id uuid)',
        'public.can_read_comment(p_comment_id uuid)',
        'public.can_create_comment(p_ticket_id uuid, p_visibility text)',
        'public.create_ticket(p_issue_summary text, p_description text, p_client_id uuid, p_service_id uuid, p_severity_id uuid)',
        'public.update_ticket_status_and_assignment(p_ticket_id uuid, p_status_id uuid, p_assigned_to uuid)',
        'public.reassign_ticket(p_ticket_id uuid, p_assigned_to uuid)',
        'public.admin_provision_profile(p_user_id uuid, p_email text, p_full_name text, p_role_id uuid, p_account_status text, p_invitation_id uuid)',
        'public.admin_create_invitation(p_email text, p_full_name text, p_role_id uuid, p_intended_account_status text, p_expires_at timestamp with time zone, p_overrides jsonb)',
        'public.admin_set_invitation_status(p_invitation_id uuid, p_invite_status text)',
        'public.admin_set_user_role(p_user_id uuid, p_role_id uuid)',
        'public.admin_set_account_status(p_user_id uuid, p_account_status text)',
        'public.admin_set_role_permission(p_role_id uuid, p_permission_key text, p_allowed boolean)',
        'public.admin_set_user_permission_override(p_user_id uuid, p_permission_key text, p_allowed boolean)',
        'public.admin_upsert_master_data(p_entity text, p_payload jsonb)'
      )
  ) THEN
    RAISE EXCEPTION 'authenticated can execute a security definer function outside the approved signatures';
  END IF;
END;
$$;
