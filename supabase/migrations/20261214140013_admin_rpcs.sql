-- Phase 3B: admin RPCs. Call these with the Admin JWT, not the service role.
-- Each function writes its business change and audit row in one transaction.
-- admin_provision_profile is required so onboarding does not insert profiles
-- with the service-role key. It is an addition to the reviewed function list.

CREATE OR REPLACE FUNCTION public.require_admin_permission(p_key text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor uuid;
BEGIN
  v_actor := auth.uid();
  IF v_actor IS NULL OR NOT EXISTS (
    SELECT 1
    FROM public.profiles AS p
    WHERE p.id = v_actor
      AND p.account_status = 'active'
  ) OR NOT public.has_permission(p_key) THEN
    RAISE EXCEPTION 'admin permission % is required', p_key
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  RETURN v_actor;
END;
$$;

REVOKE ALL ON FUNCTION public.require_admin_permission(text) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_provision_profile(
  p_user_id uuid,
  p_email text,
  p_full_name text,
  p_role_id uuid,
  p_account_status text DEFAULT 'active',
  p_invitation_id uuid DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor uuid;
  v_email text;
  v_invitation public.invitations%ROWTYPE;
BEGIN
  v_actor := public.require_admin_permission('admin.users');
  v_email := lower(btrim(p_email));

  IF v_email = '' OR p_full_name IS NULL OR btrim(p_full_name) = '' THEN
    RAISE EXCEPTION 'email and full name are required' USING ERRCODE = 'check_violation';
  END IF;

  IF p_account_status NOT IN ('active', 'inactive') THEN
    RAISE EXCEPTION 'invalid account status' USING ERRCODE = 'check_violation';
  END IF;

  IF p_invitation_id IS NOT NULL THEN
    SELECT i.*
      INTO v_invitation
    FROM public.invitations AS i
    WHERE i.id = p_invitation_id
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'invitation not found' USING ERRCODE = 'no_data_found';
    END IF;

    IF v_invitation.invite_status IS DISTINCT FROM 'invite_sent'
      OR lower(v_invitation.email) IS DISTINCT FROM v_email
      OR (
        v_invitation.expires_at IS NOT NULL
        AND v_invitation.expires_at <= pg_catalog.now()
      ) THEN
      RAISE EXCEPTION 'invitation cannot be onboarded' USING ERRCODE = 'check_violation';
    END IF;

    IF p_role_id IS DISTINCT FROM v_invitation.role_id THEN
      RAISE EXCEPTION 'role does not match the invitation' USING ERRCODE = 'check_violation';
    END IF;

    IF p_account_status IS DISTINCT FROM v_invitation.intended_account_status THEN
      RAISE EXCEPTION 'account status does not match the invitation'
        USING ERRCODE = 'check_violation';
    END IF;
  END IF;

  INSERT INTO public.profiles (
    id, email, full_name, role_id, account_status
  )
  VALUES (
    p_user_id, v_email, btrim(p_full_name), p_role_id, p_account_status
  );

  IF p_invitation_id IS NOT NULL THEN
    INSERT INTO public.user_permission_overrides (
      user_id, permission_id, allowed, updated_by
    )
    SELECT p_user_id, o.permission_id, o.allowed, v_actor
    FROM public.invitation_permission_overrides AS o
    WHERE o.invitation_id = p_invitation_id;

    UPDATE public.invitations
    SET
      invite_status = 'onboarded',
      profile_id = p_user_id,
      onboarded_at = pg_catalog.now()
    WHERE id = p_invitation_id;
  END IF;

  INSERT INTO public.user_admin_events (actor_id, target_user_id, event_type, payload)
  VALUES (
    v_actor,
    p_user_id,
    'profile_provisioned',
    jsonb_build_object(
      'role_id', p_role_id,
      'account_status', p_account_status,
      'invitation_id', p_invitation_id
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_provision_profile(uuid, text, text, uuid, text, uuid) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_create_invitation(
  p_email text,
  p_full_name text,
  p_role_id uuid,
  p_intended_account_status text DEFAULT 'active',
  p_expires_at timestamptz DEFAULT NULL,
  p_overrides jsonb DEFAULT '[]'::jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor uuid;
  v_invitation_id uuid;
  v_override jsonb;
BEGIN
  v_actor := public.require_admin_permission('admin.users');
  p_email := lower(btrim(p_email));
  v_invitation_id := extensions.gen_random_uuid();

  IF p_email = '' OR p_full_name IS NULL OR btrim(p_full_name) = '' THEN
    RAISE EXCEPTION 'email and full name are required' USING ERRCODE = 'check_violation';
  END IF;

  IF p_intended_account_status NOT IN ('active', 'inactive') THEN
    RAISE EXCEPTION 'invalid account status' USING ERRCODE = 'check_violation';
  END IF;

  INSERT INTO public.invitations (
    id, email, full_name, role_id, invite_status,
    intended_account_status, expires_at, sent_at, created_by
  )
  VALUES (
    v_invitation_id,
    p_email,
    p_full_name,
    p_role_id,
    'invite_sent',
    p_intended_account_status,
    p_expires_at,
    pg_catalog.now(),
    v_actor
  );

  FOR v_override IN
    SELECT value FROM jsonb_array_elements(COALESCE(p_overrides, '[]'::jsonb))
  LOOP
    INSERT INTO public.invitation_permission_overrides (
      invitation_id, permission_id, allowed
    )
    SELECT
      v_invitation_id,
      d.id,
      (v_override ->> 'allowed')::boolean
    FROM public.permission_definitions AS d
    WHERE d.key = v_override ->> 'key';

    IF NOT FOUND THEN
      RAISE EXCEPTION 'unknown permission %', v_override ->> 'key'
        USING ERRCODE = 'check_violation';
    END IF;
  END LOOP;

  INSERT INTO public.user_admin_events (actor_id, event_type, payload)
  VALUES (
    v_actor,
    'invitation_created',
    jsonb_build_object('invitation_id', v_invitation_id, 'email', p_email)
  );

  RETURN v_invitation_id;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_create_invitation(text, text, uuid, text, timestamptz, jsonb) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_set_user_role(
  p_user_id uuid,
  p_role_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor uuid;
  v_old_role uuid;
BEGIN
  v_actor := public.require_admin_permission('admin.users');

  SELECT role_id INTO v_old_role
  FROM public.profiles
  WHERE id = p_user_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'profile not found' USING ERRCODE = 'no_data_found';
  END IF;

  IF v_old_role IS NOT DISTINCT FROM p_role_id THEN
    RETURN;
  END IF;

  UPDATE public.profiles
  SET role_id = p_role_id, updated_at = pg_catalog.now()
  WHERE id = p_user_id;

  INSERT INTO public.user_role_change_events (
    user_id, old_role_id, new_role_id, changed_by
  )
  VALUES (p_user_id, v_old_role, p_role_id, v_actor);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_user_role(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_set_account_status(
  p_user_id uuid,
  p_account_status text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor uuid;
BEGIN
  v_actor := public.require_admin_permission('admin.users');

  IF p_account_status NOT IN ('active', 'inactive') THEN
    RAISE EXCEPTION 'invalid account status' USING ERRCODE = 'check_violation';
  END IF;

  UPDATE public.profiles
  SET
    account_status = p_account_status,
    updated_at = pg_catalog.now(),
    deactivated_at = CASE
      WHEN p_account_status = 'inactive' THEN pg_catalog.now()
      ELSE NULL
    END,
    deactivated_by = CASE
      WHEN p_account_status = 'inactive' THEN v_actor
      ELSE NULL
    END
  WHERE id = p_user_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'profile not found' USING ERRCODE = 'no_data_found';
  END IF;

  INSERT INTO public.user_admin_events (actor_id, target_user_id, event_type, payload)
  VALUES (
    v_actor,
    p_user_id,
    'account_status_changed',
    jsonb_build_object('account_status', p_account_status)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_account_status(uuid, text) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_set_role_permission(
  p_role_id uuid,
  p_permission_key text,
  p_allowed boolean
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor uuid;
  v_permission_id uuid;
  v_old boolean;
BEGIN
  v_actor := public.require_admin_permission('admin.permissions');

  SELECT id INTO v_permission_id
  FROM public.permission_definitions
  WHERE key = p_permission_key;

  IF v_permission_id IS NULL THEN
    RAISE EXCEPTION 'unknown permission' USING ERRCODE = 'check_violation';
  END IF;

  SELECT allowed INTO v_old
  FROM public.role_permissions
  WHERE role_id = p_role_id
    AND permission_id = v_permission_id;

  IF FOUND AND v_old IS NOT DISTINCT FROM p_allowed THEN
    RETURN;
  END IF;

  INSERT INTO public.role_permissions (role_id, permission_id, allowed)
  VALUES (p_role_id, v_permission_id, p_allowed)
  ON CONFLICT (role_id, permission_id)
  DO UPDATE SET allowed = EXCLUDED.allowed;

  INSERT INTO public.role_permission_change_events (
    role_id, permission_id, old_allowed, new_allowed, changed_by
  )
  VALUES (p_role_id, v_permission_id, v_old, p_allowed, v_actor);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_role_permission(uuid, text, boolean) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_set_user_permission_override(
  p_user_id uuid,
  p_permission_key text,
  p_allowed boolean
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor uuid;
  v_permission_id uuid;
  v_old boolean;
BEGIN
  v_actor := public.require_admin_permission('admin.permissions');

  SELECT id INTO v_permission_id
  FROM public.permission_definitions
  WHERE key = p_permission_key;

  IF v_permission_id IS NULL THEN
    RAISE EXCEPTION 'unknown permission' USING ERRCODE = 'check_violation';
  END IF;

  SELECT allowed INTO v_old
  FROM public.user_permission_overrides
  WHERE user_id = p_user_id
    AND permission_id = v_permission_id;

  IF FOUND AND v_old IS NOT DISTINCT FROM p_allowed THEN
    RETURN;
  END IF;

  INSERT INTO public.user_permission_overrides (
    user_id, permission_id, allowed, updated_by
  )
  VALUES (p_user_id, v_permission_id, p_allowed, v_actor)
  ON CONFLICT (user_id, permission_id)
  DO UPDATE SET allowed = EXCLUDED.allowed, updated_by = EXCLUDED.updated_by;

  INSERT INTO public.user_permission_override_change_events (
    user_id, permission_id, old_allowed, new_allowed, changed_by
  )
  VALUES (p_user_id, v_permission_id, v_old, p_allowed, v_actor);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_user_permission_override(uuid, text, boolean) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_upsert_master_data(
  p_entity text,
  p_payload jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor uuid;
  v_id uuid;
BEGIN
  v_actor := public.require_admin_permission('admin.config');
  v_id := NULLIF(p_payload ->> 'id', '')::uuid;

  IF p_entity = 'client' THEN
    IF v_id IS NULL THEN
      v_id := extensions.gen_random_uuid();
      INSERT INTO public.clients (id, name, code, is_active)
      VALUES (
        v_id,
        p_payload ->> 'name',
        NULLIF(p_payload ->> 'code', ''),
        COALESCE((p_payload ->> 'is_active')::boolean, true)
      );
    ELSE
      UPDATE public.clients
      SET
        name = COALESCE(p_payload ->> 'name', name),
        code = CASE
          WHEN p_payload ? 'code' THEN NULLIF(p_payload ->> 'code', '')
          ELSE code
        END,
        is_active = COALESCE((p_payload ->> 'is_active')::boolean, is_active),
        updated_at = pg_catalog.now()
      WHERE id = v_id;

      IF NOT FOUND THEN
        RAISE EXCEPTION 'client not found' USING ERRCODE = 'no_data_found';
      END IF;
    END IF;
  ELSIF p_entity = 'client_cs_user' THEN
    IF COALESCE((p_payload ->> 'unmap')::boolean, false) THEN
      DELETE FROM public.client_cs_users
      WHERE client_id = (p_payload ->> 'client_id')::uuid
        AND user_id = (p_payload ->> 'user_id')::uuid;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'client mapping not found' USING ERRCODE = 'no_data_found';
      END IF;
      v_id := (p_payload ->> 'client_id')::uuid;
    ELSE
      IF NOT EXISTS (
        SELECT 1
        FROM public.profiles AS p
        JOIN public.roles AS r ON r.id = p.role_id
        WHERE p.id = (p_payload ->> 'user_id')::uuid
          AND r.code = 'cs'
      ) THEN
        RAISE EXCEPTION 'client mapping requires a cs user' USING ERRCODE = 'check_violation';
      END IF;

      INSERT INTO public.client_cs_users (client_id, user_id, assigned_by)
      VALUES (
        (p_payload ->> 'client_id')::uuid,
        (p_payload ->> 'user_id')::uuid,
        v_actor
      )
      ON CONFLICT (client_id, user_id) DO NOTHING;
      v_id := (p_payload ->> 'client_id')::uuid;
    END IF;
  ELSIF p_entity = 'service' THEN
    IF v_id IS NULL THEN
      v_id := extensions.gen_random_uuid();
      INSERT INTO public.services (id, code, display_name, sort_order, is_active)
      VALUES (
        v_id,
        p_payload ->> 'code',
        p_payload ->> 'display_name',
        COALESCE((p_payload ->> 'sort_order')::smallint, 0),
        COALESCE((p_payload ->> 'is_active')::boolean, true)
      );
    ELSE
      UPDATE public.services
      SET
        display_name = COALESCE(p_payload ->> 'display_name', display_name),
        sort_order = COALESCE((p_payload ->> 'sort_order')::smallint, sort_order),
        is_active = COALESCE((p_payload ->> 'is_active')::boolean, is_active)
      WHERE id = v_id;

      IF NOT FOUND THEN
        RAISE EXCEPTION 'service not found' USING ERRCODE = 'no_data_found';
      END IF;
    END IF;
  ELSIF p_entity = 'severity' THEN
    IF v_id IS NULL THEN
      v_id := extensions.gen_random_uuid();
      INSERT INTO public.severities (id, code, display_name, sort_order, is_active)
      VALUES (
        v_id,
        p_payload ->> 'code',
        p_payload ->> 'display_name',
        COALESCE((p_payload ->> 'sort_order')::smallint, 0),
        COALESCE((p_payload ->> 'is_active')::boolean, true)
      );
    ELSE
      UPDATE public.severities
      SET
        display_name = COALESCE(p_payload ->> 'display_name', display_name),
        sort_order = COALESCE((p_payload ->> 'sort_order')::smallint, sort_order),
        is_active = COALESCE((p_payload ->> 'is_active')::boolean, is_active)
      WHERE id = v_id;

      IF NOT FOUND THEN
        RAISE EXCEPTION 'severity not found' USING ERRCODE = 'no_data_found';
      END IF;
    END IF;
  ELSIF p_entity = 'status' THEN
    IF v_id IS NULL THEN
      v_id := extensions.gen_random_uuid();
      INSERT INTO public.ticket_statuses (
        id, code, display_name, sort_order, is_active, requires_assignee, assignee_role_id
      )
      VALUES (
        v_id,
        p_payload ->> 'code',
        p_payload ->> 'display_name',
        COALESCE((p_payload ->> 'sort_order')::smallint, 0),
        COALESCE((p_payload ->> 'is_active')::boolean, true),
        COALESCE((p_payload ->> 'requires_assignee')::boolean, false),
        NULLIF(p_payload ->> 'assignee_role_id', '')::uuid
      );
    ELSE
      UPDATE public.ticket_statuses
      SET
        display_name = COALESCE(p_payload ->> 'display_name', display_name),
        sort_order = COALESCE((p_payload ->> 'sort_order')::smallint, sort_order),
        is_active = COALESCE((p_payload ->> 'is_active')::boolean, is_active),
        requires_assignee = COALESCE((p_payload ->> 'requires_assignee')::boolean, requires_assignee),
        assignee_role_id = CASE
          WHEN p_payload ? 'assignee_role_id'
            THEN NULLIF(p_payload ->> 'assignee_role_id', '')::uuid
          ELSE assignee_role_id
        END
      WHERE id = v_id;

      IF NOT FOUND THEN
        RAISE EXCEPTION 'status not found' USING ERRCODE = 'no_data_found';
      END IF;
    END IF;
  ELSIF p_entity = 'ticket_id_settings' THEN
    v_id := NULLIF(p_payload ->> 'id', '')::uuid;
    IF v_id IS NULL THEN
      RAISE EXCEPTION 'ticket id settings id is required' USING ERRCODE = 'check_violation';
    END IF;
    UPDATE public.ticket_id_settings
    SET
      prefix = COALESCE(p_payload ->> 'prefix', prefix),
      include_year = COALESCE((p_payload ->> 'include_year')::boolean, include_year),
      year_format = COALESCE(p_payload ->> 'year_format', year_format),
      sequence_padding = COALESCE((p_payload ->> 'sequence_padding')::smallint, sequence_padding),
      separator = COALESCE(p_payload ->> 'separator', separator),
      format_template = COALESCE(p_payload ->> 'format_template', format_template),
      reset_sequence_each_year = COALESCE(
        (p_payload ->> 'reset_sequence_each_year')::boolean,
        reset_sequence_each_year
      ),
      updated_at = pg_catalog.now(),
      updated_by = v_actor
    WHERE id = v_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'ticket id settings not found' USING ERRCODE = 'no_data_found';
    END IF;
  ELSE
    RAISE EXCEPTION 'unsupported master data entity' USING ERRCODE = 'check_violation';
  END IF;

  INSERT INTO public.user_admin_events (actor_id, event_type, payload)
  VALUES (
    v_actor,
    'master_data_upsert',
    jsonb_build_object('entity', p_entity, 'id', v_id)
  );

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_upsert_master_data(text, jsonb) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_set_invitation_status(
  p_invitation_id uuid,
  p_invite_status text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor uuid;
  v_current text;
BEGIN
  v_actor := public.require_admin_permission('admin.users');

  IF p_invite_status NOT IN ('invite_sent', 'invite_expired', 'invite_revoked') THEN
    RAISE EXCEPTION 'invalid invitation status' USING ERRCODE = 'check_violation';
  END IF;

  SELECT invite_status
    INTO v_current
  FROM public.invitations
  WHERE id = p_invitation_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'invitation not found' USING ERRCODE = 'no_data_found';
  END IF;

  IF v_current IS DISTINCT FROM 'invite_sent' THEN
    RAISE EXCEPTION 'only an open invitation can be resent, expired, or revoked'
      USING ERRCODE = 'check_violation';
  END IF;

  UPDATE public.invitations
  SET
    invite_status = p_invite_status,
    sent_at = CASE
      WHEN p_invite_status = 'invite_sent' THEN pg_catalog.now()
      ELSE sent_at
    END,
    revoked_at = CASE
      WHEN p_invite_status = 'invite_revoked' THEN pg_catalog.now()
      ELSE revoked_at
    END
  WHERE id = p_invitation_id;

  INSERT INTO public.user_admin_events (actor_id, event_type, payload)
  VALUES (
    v_actor,
    'invitation_status_changed',
    jsonb_build_object(
      'invitation_id', p_invitation_id,
      'invite_status', p_invite_status
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_invitation_status(uuid, text) FROM PUBLIC, anon, authenticated, service_role;
