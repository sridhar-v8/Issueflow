-- Phase 3B: feature permissions. Status selection is not a permission key.

CREATE TABLE IF NOT EXISTS public.permission_definitions (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  key text NOT NULL UNIQUE,
  display_name text NOT NULL,
  description text,
  category text NOT NULL
);

CREATE TABLE IF NOT EXISTS public.role_permissions (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  role_id uuid NOT NULL REFERENCES public.roles (id),
  permission_id uuid NOT NULL REFERENCES public.permission_definitions (id),
  allowed boolean NOT NULL,
  CONSTRAINT role_permissions_role_permission_key UNIQUE (role_id, permission_id)
);

CREATE TABLE IF NOT EXISTS public.user_permission_overrides (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles (id),
  permission_id uuid NOT NULL REFERENCES public.permission_definitions (id),
  allowed boolean NOT NULL,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_by uuid REFERENCES public.profiles (id),
  CONSTRAINT user_permission_overrides_user_permission_key UNIQUE (user_id, permission_id)
);

CREATE INDEX IF NOT EXISTS user_permission_overrides_user_idx
  ON public.user_permission_overrides (user_id);
