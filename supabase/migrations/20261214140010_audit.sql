-- Phase 3B: append-only history. Authenticated users receive SELECT only.

CREATE TABLE IF NOT EXISTS public.ticket_status_events (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  ticket_id uuid NOT NULL REFERENCES public.tickets (id),
  actor_id uuid NOT NULL REFERENCES public.profiles (id),
  from_status_id uuid REFERENCES public.ticket_statuses (id),
  to_status_id uuid NOT NULL REFERENCES public.ticket_statuses (id),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);

CREATE INDEX IF NOT EXISTS ticket_status_events_ticket_idx
  ON public.ticket_status_events (ticket_id, created_at);

CREATE TABLE IF NOT EXISTS public.ticket_assignment_events (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  ticket_id uuid NOT NULL REFERENCES public.tickets (id),
  actor_id uuid NOT NULL REFERENCES public.profiles (id),
  from_assignee_id uuid REFERENCES public.profiles (id),
  to_assignee_id uuid REFERENCES public.profiles (id),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);

CREATE INDEX IF NOT EXISTS ticket_assignment_events_ticket_idx
  ON public.ticket_assignment_events (ticket_id, created_at);

CREATE TABLE IF NOT EXISTS public.ticket_field_change_events (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  ticket_id uuid NOT NULL REFERENCES public.tickets (id),
  actor_id uuid NOT NULL REFERENCES public.profiles (id),
  field_name text NOT NULL,
  old_value text,
  new_value text,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);

CREATE INDEX IF NOT EXISTS ticket_field_change_events_ticket_idx
  ON public.ticket_field_change_events (ticket_id, created_at);

CREATE TABLE IF NOT EXISTS public.user_admin_events (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  actor_id uuid NOT NULL REFERENCES public.profiles (id),
  target_user_id uuid REFERENCES public.profiles (id),
  event_type text NOT NULL,
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);

CREATE TABLE IF NOT EXISTS public.user_role_change_events (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles (id),
  old_role_id uuid NOT NULL REFERENCES public.roles (id),
  new_role_id uuid NOT NULL REFERENCES public.roles (id),
  changed_by uuid NOT NULL REFERENCES public.profiles (id),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);

CREATE TABLE IF NOT EXISTS public.role_permission_change_events (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  role_id uuid NOT NULL REFERENCES public.roles (id),
  permission_id uuid NOT NULL REFERENCES public.permission_definitions (id),
  old_allowed boolean,
  new_allowed boolean NOT NULL,
  changed_by uuid NOT NULL REFERENCES public.profiles (id),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);

CREATE TABLE IF NOT EXISTS public.user_permission_override_change_events (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles (id),
  permission_id uuid NOT NULL REFERENCES public.permission_definitions (id),
  old_allowed boolean,
  new_allowed boolean NOT NULL,
  changed_by uuid NOT NULL REFERENCES public.profiles (id),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);
