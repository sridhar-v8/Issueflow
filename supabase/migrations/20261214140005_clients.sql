-- Phase 3B: clients and CS mappings. Clients have no login.

CREATE TABLE IF NOT EXISTS public.clients (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  name text NOT NULL,
  code text UNIQUE,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);

CREATE TABLE IF NOT EXISTS public.client_cs_users (
  client_id uuid NOT NULL REFERENCES public.clients (id),
  user_id uuid NOT NULL REFERENCES public.profiles (id),
  assigned_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  assigned_by uuid REFERENCES public.profiles (id),
  PRIMARY KEY (client_id, user_id)
);

CREATE INDEX IF NOT EXISTS client_cs_users_user_idx
  ON public.client_cs_users (user_id);
