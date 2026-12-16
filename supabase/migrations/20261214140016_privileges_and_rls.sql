-- Phase 3B: privileges and RLS.
-- RLS does not grant SQL privileges. Grants below are the privilege boundary.
-- service_role bypasses RLS, so it receives no table or function privileges here.

ALTER DEFAULT PRIVILEGES IN SCHEMA public
  REVOKE ALL ON TABLES FROM PUBLIC, anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public
  REVOKE ALL ON SEQUENCES FROM PUBLIC, anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public
  REVOKE ALL ON FUNCTIONS FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON TABLE
  public.roles,
  public.profiles,
  public.permission_definitions,
  public.role_permissions,
  public.user_permission_overrides,
  public.invitations,
  public.invitation_permission_overrides,
  public.clients,
  public.client_cs_users,
  public.services,
  public.severities,
  public.ticket_statuses,
  public.ticket_id_settings,
  public.ticket_number_sequences,
  public.tickets,
  public.ticket_comments,
  public.ticket_status_events,
  public.ticket_assignment_events,
  public.ticket_field_change_events,
  public.user_admin_events,
  public.user_role_change_events,
  public.role_permission_change_events,
  public.user_permission_override_change_events
FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION
  public.prevent_last_active_admin(),
  public.current_profile(),
  public.has_permission(text),
  public.can_view_ticket(uuid),
  public.can_read_comment(uuid),
  public.can_create_comment(uuid, text),
  public.allocate_ticket_number(),
  public.create_ticket(text, text, uuid, uuid, uuid),
  public.update_ticket_status_and_assignment(uuid, uuid, uuid),
  public.reassign_ticket(uuid, uuid),
  public.require_admin_permission(text),
  public.admin_provision_profile(uuid, text, text, uuid, text, uuid),
  public.admin_create_invitation(text, text, uuid, text, timestamptz, jsonb),
  public.admin_set_invitation_status(uuid, text),
  public.admin_set_user_role(uuid, uuid),
  public.admin_set_account_status(uuid, text),
  public.admin_set_role_permission(uuid, text, boolean),
  public.admin_set_user_permission_override(uuid, text, boolean),
  public.admin_upsert_master_data(text, jsonb),
  public.record_ticket_field_changes()
FROM PUBLIC, anon, authenticated, service_role;

GRANT SELECT ON
  public.roles,
  public.profiles,
  public.permission_definitions,
  public.role_permissions,
  public.user_permission_overrides,
  public.invitations,
  public.invitation_permission_overrides,
  public.clients,
  public.client_cs_users,
  public.services,
  public.severities,
  public.ticket_statuses,
  public.ticket_id_settings,
  public.tickets,
  public.ticket_comments,
  public.ticket_status_events,
  public.ticket_assignment_events,
  public.ticket_field_change_events,
  public.user_admin_events,
  public.user_role_change_events,
  public.role_permission_change_events,
  public.user_permission_override_change_events
TO authenticated;

GRANT INSERT ON public.ticket_comments TO authenticated;

GRANT UPDATE (
  issue_summary,
  description,
  client_id,
  service_id,
  severity_id
) ON public.tickets TO authenticated;

GRANT EXECUTE ON FUNCTION
  public.current_profile(),
  public.has_permission(text),
  public.can_view_ticket(uuid),
  public.can_read_comment(uuid),
  public.can_create_comment(uuid, text),
  public.create_ticket(text, text, uuid, uuid, uuid),
  public.update_ticket_status_and_assignment(uuid, uuid, uuid),
  public.reassign_ticket(uuid, uuid),
  public.admin_provision_profile(uuid, text, text, uuid, text, uuid),
  public.admin_create_invitation(text, text, uuid, text, timestamptz, jsonb),
  public.admin_set_invitation_status(uuid, text),
  public.admin_set_user_role(uuid, uuid),
  public.admin_set_account_status(uuid, text),
  public.admin_set_role_permission(uuid, text, boolean),
  public.admin_set_user_permission_override(uuid, text, boolean),
  public.admin_upsert_master_data(text, jsonb)
TO authenticated;

ALTER TABLE public.roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.permission_definitions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.role_permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_permission_overrides ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invitations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invitation_permission_overrides ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.clients ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.client_cs_users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.services ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.severities ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ticket_statuses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ticket_id_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ticket_number_sequences ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tickets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ticket_comments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ticket_status_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ticket_assignment_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ticket_field_change_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_admin_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_role_change_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.role_permission_change_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_permission_override_change_events ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS roles_select ON public.roles;
CREATE POLICY roles_select ON public.roles
FOR SELECT TO authenticated
USING (true);

DROP POLICY IF EXISTS profiles_select ON public.profiles;
CREATE POLICY profiles_select ON public.profiles
FOR SELECT TO authenticated
USING (
  id = auth.uid()
  OR public.has_permission('admin.users')
  OR (
    account_status = 'active'
    AND (
      public.has_permission('tickets.assign')
      OR public.has_permission('tickets.reassign')
    )
  )
  OR EXISTS (
    SELECT 1
    FROM public.tickets AS t
    WHERE (t.assigned_to = profiles.id OR t.created_by = profiles.id)
      AND public.can_view_ticket(t.id)
  )
);

DROP POLICY IF EXISTS permission_definitions_select ON public.permission_definitions;
CREATE POLICY permission_definitions_select ON public.permission_definitions
FOR SELECT TO authenticated
USING (true);

DROP POLICY IF EXISTS role_permissions_select ON public.role_permissions;
CREATE POLICY role_permissions_select ON public.role_permissions
FOR SELECT TO authenticated
USING (
  public.has_permission('admin.permissions')
  OR role_id = (SELECT p.role_id FROM public.profiles AS p WHERE p.id = auth.uid())
);

DROP POLICY IF EXISTS user_permission_overrides_select ON public.user_permission_overrides;
CREATE POLICY user_permission_overrides_select ON public.user_permission_overrides
FOR SELECT TO authenticated
USING (user_id = auth.uid() OR public.has_permission('admin.permissions'));

DROP POLICY IF EXISTS invitations_select ON public.invitations;
CREATE POLICY invitations_select ON public.invitations
FOR SELECT TO authenticated
USING (public.has_permission('admin.users'));

DROP POLICY IF EXISTS invitation_permission_overrides_select ON public.invitation_permission_overrides;
CREATE POLICY invitation_permission_overrides_select ON public.invitation_permission_overrides
FOR SELECT TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.invitations AS i
    WHERE i.id = invitation_id
      AND public.has_permission('admin.users')
  )
);

DROP POLICY IF EXISTS clients_select ON public.clients;
CREATE POLICY clients_select ON public.clients
FOR SELECT TO authenticated
USING (
  public.has_permission('admin.config')
  OR public.has_permission('clients.access')
  OR EXISTS (
    SELECT 1
    FROM public.tickets AS t
    WHERE t.client_id = clients.id
      AND public.can_view_ticket(t.id)
  )
);

DROP POLICY IF EXISTS client_cs_users_select ON public.client_cs_users;
CREATE POLICY client_cs_users_select ON public.client_cs_users
FOR SELECT TO authenticated
USING (user_id = auth.uid() OR public.has_permission('admin.config'));

DROP POLICY IF EXISTS services_select ON public.services;
CREATE POLICY services_select ON public.services
FOR SELECT TO authenticated
USING (true);

DROP POLICY IF EXISTS severities_select ON public.severities;
CREATE POLICY severities_select ON public.severities
FOR SELECT TO authenticated
USING (true);

DROP POLICY IF EXISTS ticket_statuses_select ON public.ticket_statuses;
CREATE POLICY ticket_statuses_select ON public.ticket_statuses
FOR SELECT TO authenticated
USING (true);

DROP POLICY IF EXISTS ticket_id_settings_select ON public.ticket_id_settings;
CREATE POLICY ticket_id_settings_select ON public.ticket_id_settings
FOR SELECT TO authenticated
USING (true);

DROP POLICY IF EXISTS tickets_select ON public.tickets;
CREATE POLICY tickets_select ON public.tickets
FOR SELECT TO authenticated
USING (public.can_view_ticket(id));

DROP POLICY IF EXISTS tickets_update ON public.tickets;
CREATE POLICY tickets_update ON public.tickets
FOR UPDATE TO authenticated
USING (public.can_view_ticket(id) AND public.has_permission('tickets.edit'))
WITH CHECK (
  public.can_view_ticket(id)
  AND public.has_permission('tickets.edit')
  AND (
    NOT EXISTS (
      SELECT 1
      FROM public.profiles AS p
      JOIN public.roles AS r ON r.id = p.role_id
      WHERE p.id = auth.uid()
        AND r.code = 'cs'
    )
    OR EXISTS (
      SELECT 1
      FROM public.client_cs_users AS m
      WHERE m.client_id = tickets.client_id
        AND m.user_id = auth.uid()
    )
  )
);

DROP POLICY IF EXISTS ticket_comments_select ON public.ticket_comments;
CREATE POLICY ticket_comments_select ON public.ticket_comments
FOR SELECT TO authenticated
USING (
  public.can_view_ticket(ticket_id)
  AND (
    (visibility = 'internal' AND public.has_permission('comments.internal.read'))
    OR (
      visibility = 'customer_facing'
      AND public.has_permission('comments.customer_facing.read')
    )
  )
);

DROP POLICY IF EXISTS ticket_comments_insert ON public.ticket_comments;
CREATE POLICY ticket_comments_insert ON public.ticket_comments
FOR INSERT TO authenticated
WITH CHECK (
  author_id = auth.uid()
  AND visibility IN ('internal', 'customer_facing')
  AND public.can_create_comment(ticket_id, visibility)
);

DROP POLICY IF EXISTS ticket_status_events_select ON public.ticket_status_events;
CREATE POLICY ticket_status_events_select ON public.ticket_status_events
FOR SELECT TO authenticated
USING (public.can_view_ticket(ticket_id));

DROP POLICY IF EXISTS ticket_assignment_events_select ON public.ticket_assignment_events;
CREATE POLICY ticket_assignment_events_select ON public.ticket_assignment_events
FOR SELECT TO authenticated
USING (public.can_view_ticket(ticket_id));

DROP POLICY IF EXISTS ticket_field_change_events_select ON public.ticket_field_change_events;
CREATE POLICY ticket_field_change_events_select ON public.ticket_field_change_events
FOR SELECT TO authenticated
USING (public.can_view_ticket(ticket_id));

DROP POLICY IF EXISTS user_admin_events_select ON public.user_admin_events;
CREATE POLICY user_admin_events_select ON public.user_admin_events
FOR SELECT TO authenticated
USING (public.has_permission('admin.users'));

DROP POLICY IF EXISTS user_role_change_events_select ON public.user_role_change_events;
CREATE POLICY user_role_change_events_select ON public.user_role_change_events
FOR SELECT TO authenticated
USING (user_id = auth.uid() OR public.has_permission('admin.users'));

DROP POLICY IF EXISTS role_permission_change_events_select ON public.role_permission_change_events;
CREATE POLICY role_permission_change_events_select ON public.role_permission_change_events
FOR SELECT TO authenticated
USING (public.has_permission('admin.permissions'));

DROP POLICY IF EXISTS user_permission_override_change_events_select
  ON public.user_permission_override_change_events;
CREATE POLICY user_permission_override_change_events_select
ON public.user_permission_override_change_events
FOR SELECT TO authenticated
USING (user_id = auth.uid() OR public.has_permission('admin.permissions'));

-- Re-assert after grants. service_role bypasses RLS, so it must not keep table DML.
REVOKE INSERT, UPDATE, DELETE, SELECT ON TABLE
  public.roles,
  public.profiles,
  public.permission_definitions,
  public.role_permissions,
  public.user_permission_overrides,
  public.invitations,
  public.invitation_permission_overrides,
  public.clients,
  public.client_cs_users,
  public.services,
  public.severities,
  public.ticket_statuses,
  public.ticket_id_settings,
  public.ticket_number_sequences,
  public.tickets,
  public.ticket_comments,
  public.ticket_status_events,
  public.ticket_assignment_events,
  public.ticket_field_change_events,
  public.user_admin_events,
  public.user_role_change_events,
  public.role_permission_change_events,
  public.user_permission_override_change_events
FROM service_role;
