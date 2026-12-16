-- Phase 3B: helpers used by RLS and RPCs.
-- SECURITY DEFINER bypasses RLS, so each function checks auth.uid() itself.

CREATE OR REPLACE FUNCTION public.current_profile()
RETURNS public.profiles
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT p.*
  FROM public.profiles AS p
  WHERE p.id = auth.uid()
    AND p.account_status = 'active';
$$;

REVOKE ALL ON FUNCTION public.current_profile() FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.has_permission(p_key text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT CASE
    WHEN auth.uid() IS NULL THEN false
    ELSE COALESCE(
      (
        SELECT o.allowed
        FROM public.user_permission_overrides AS o
        JOIN public.permission_definitions AS d ON d.id = o.permission_id
        JOIN public.profiles AS p ON p.id = o.user_id
        WHERE o.user_id = auth.uid()
          AND d.key = p_key
          AND p.account_status = 'active'
      ),
      (
        SELECT rp.allowed
        FROM public.profiles AS p
        JOIN public.role_permissions AS rp ON rp.role_id = p.role_id
        JOIN public.permission_definitions AS d ON d.id = rp.permission_id
        WHERE p.id = auth.uid()
          AND p.account_status = 'active'
          AND d.key = p_key
      ),
      false
    )
  END;
$$;

REVOKE ALL ON FUNCTION public.has_permission(text) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.can_view_ticket(p_ticket_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.tickets AS t
    JOIN public.profiles AS p ON p.id = auth.uid()
    JOIN public.roles AS r ON r.id = p.role_id
    WHERE t.id = p_ticket_id
      AND p.account_status = 'active'
      AND public.has_permission('tickets.view')
      AND (
        r.code = 'admin'
        OR (
          r.code = 'cs'
          AND t.created_by = auth.uid()
          AND EXISTS (
            SELECT 1
            FROM public.client_cs_users AS m
            WHERE m.client_id = t.client_id
              AND m.user_id = auth.uid()
          )
        )
        OR (
          r.code IN ('qa', 'developer')
          AND (
            public.has_permission('tickets.tab.all')
            OR (
              public.has_permission('tickets.tab.my')
              AND t.assigned_to = auth.uid()
            )
          )
        )
      )
  );
$$;

REVOKE ALL ON FUNCTION public.can_view_ticket(uuid) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.can_read_comment(p_comment_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.ticket_comments AS c
    WHERE c.id = p_comment_id
      AND public.can_view_ticket(c.ticket_id)
      AND (
        (c.visibility = 'internal' AND public.has_permission('comments.internal.read'))
        OR (
          c.visibility = 'customer_facing'
          AND public.has_permission('comments.customer_facing.read')
        )
      )
  );
$$;

REVOKE ALL ON FUNCTION public.can_read_comment(uuid) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.can_create_comment(
  p_ticket_id uuid,
  p_visibility text
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.can_view_ticket(p_ticket_id)
    AND p_visibility IN ('internal', 'customer_facing')
    AND (
      (p_visibility = 'internal' AND public.has_permission('comments.internal.create'))
      OR (
        p_visibility = 'customer_facing'
        AND public.has_permission('comments.customer_facing.create')
      )
    );
$$;

REVOKE ALL ON FUNCTION public.can_create_comment(uuid, text) FROM PUBLIC, anon, authenticated, service_role;
