-- Phase 3B: tickets. Direct INSERT is revoked later. status_id and assigned_to
-- are not included in the authenticated UPDATE grant.

CREATE TABLE IF NOT EXISTS public.tickets (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  ticket_number text NOT NULL UNIQUE,
  issue_summary text NOT NULL,
  description text,
  client_id uuid NOT NULL REFERENCES public.clients (id),
  service_id uuid REFERENCES public.services (id),
  severity_id uuid NOT NULL REFERENCES public.severities (id),
  status_id uuid NOT NULL REFERENCES public.ticket_statuses (id),
  assigned_to uuid REFERENCES public.profiles (id),
  created_by uuid NOT NULL REFERENCES public.profiles (id),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  closed_at timestamptz,
  resolved_at timestamptz,
  first_assigned_at timestamptz,
  reopened_count integer NOT NULL DEFAULT 0,
  CONSTRAINT tickets_reopened_count_check CHECK (reopened_count >= 0)
);

CREATE INDEX IF NOT EXISTS tickets_created_by_client_idx
  ON public.tickets (created_by, client_id);

CREATE INDEX IF NOT EXISTS tickets_assigned_to_idx ON public.tickets (assigned_to);
CREATE INDEX IF NOT EXISTS tickets_status_id_idx ON public.tickets (status_id);
CREATE INDEX IF NOT EXISTS tickets_client_id_idx ON public.tickets (client_id);
CREATE INDEX IF NOT EXISTS tickets_created_at_idx ON public.tickets (created_at);
CREATE INDEX IF NOT EXISTS tickets_updated_at_idx ON public.tickets (updated_at);
