-- Phase 3B: application profiles linked to Supabase Auth.

CREATE TABLE IF NOT EXISTS public.profiles (
  id uuid PRIMARY KEY REFERENCES auth.users (id) ON DELETE RESTRICT,
  email text NOT NULL,
  full_name text NOT NULL,
  role_id uuid NOT NULL REFERENCES public.roles (id),
  account_status text NOT NULL DEFAULT 'active',
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  deactivated_at timestamptz,
  deactivated_by uuid REFERENCES public.profiles (id),
  CONSTRAINT profiles_account_status_check CHECK (account_status IN ('active', 'inactive'))
);

CREATE UNIQUE INDEX IF NOT EXISTS profiles_email_lower_idx
  ON public.profiles (lower(email));

CREATE INDEX IF NOT EXISTS profiles_role_id_idx ON public.profiles (role_id);

CREATE INDEX IF NOT EXISTS profiles_active_role_idx
  ON public.profiles (role_id)
  WHERE account_status = 'active';

CREATE OR REPLACE FUNCTION public.prevent_last_active_admin()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_admin_role uuid;
  v_remaining integer;
BEGIN
  SELECT r.id
    INTO v_admin_role
  FROM public.roles AS r
  WHERE r.code = 'admin';

  IF v_admin_role IS NULL THEN
    RETURN NEW;
  END IF;

  IF OLD.role_id = v_admin_role AND OLD.account_status = 'active' THEN
    IF NEW.role_id IS DISTINCT FROM v_admin_role
      OR NEW.account_status IS DISTINCT FROM 'active' THEN
      PERFORM p.id
      FROM public.profiles AS p
      WHERE p.role_id = v_admin_role
        AND p.account_status = 'active'
      FOR UPDATE;

      SELECT count(*)
        INTO v_remaining
      FROM public.profiles AS p
      WHERE p.role_id = v_admin_role
        AND p.account_status = 'active'
        AND p.id <> OLD.id;

      IF v_remaining = 0 THEN
        RAISE EXCEPTION 'at least one active admin is required'
          USING ERRCODE = 'check_violation';
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.prevent_last_active_admin() FROM PUBLIC, anon, authenticated, service_role;

DROP TRIGGER IF EXISTS profiles_prevent_last_active_admin ON public.profiles;

CREATE TRIGGER profiles_prevent_last_active_admin
BEFORE UPDATE OF role_id, account_status ON public.profiles
FOR EACH ROW
EXECUTE FUNCTION public.prevent_last_active_admin();
