-- Phase 3B: extensions and role catalog.
-- Forward-only migration. Does not connect to a remote project by itself.

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

CREATE TABLE IF NOT EXISTS public.roles (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  code text NOT NULL UNIQUE,
  display_name text NOT NULL,
  sort_order smallint NOT NULL DEFAULT 0,
  CONSTRAINT roles_code_check CHECK (code IN ('admin', 'cs', 'qa', 'developer'))
);
