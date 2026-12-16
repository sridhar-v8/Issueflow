-- Phase 3B: comments. INSERT is granted to authenticated and constrained by RLS.

CREATE TABLE IF NOT EXISTS public.ticket_comments (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  ticket_id uuid NOT NULL REFERENCES public.tickets (id),
  author_id uuid NOT NULL REFERENCES public.profiles (id),
  body text NOT NULL,
  visibility text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT ticket_comments_visibility_check CHECK (
    visibility IN ('internal', 'customer_facing')
  )
);

CREATE INDEX IF NOT EXISTS ticket_comments_ticket_created_idx
  ON public.ticket_comments (ticket_id, created_at);
