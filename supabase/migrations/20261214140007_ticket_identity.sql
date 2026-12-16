-- Phase 3B: configurable ticket numbers. Sequences are not client-writable.

CREATE TABLE IF NOT EXISTS public.ticket_id_settings (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  prefix text NOT NULL,
  include_year boolean NOT NULL DEFAULT true,
  year_format text NOT NULL DEFAULT 'YYYY',
  sequence_padding smallint NOT NULL DEFAULT 6,
  separator text NOT NULL DEFAULT '-',
  format_template text NOT NULL,
  reset_sequence_each_year boolean NOT NULL DEFAULT true,
  is_active boolean NOT NULL DEFAULT true,
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_by uuid REFERENCES public.profiles (id),
  CONSTRAINT ticket_id_settings_padding_check CHECK (sequence_padding BETWEEN 1 AND 12)
);

CREATE UNIQUE INDEX IF NOT EXISTS ticket_id_settings_one_active_idx
  ON public.ticket_id_settings ((true))
  WHERE is_active;

CREATE TABLE IF NOT EXISTS public.ticket_number_sequences (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  settings_id uuid NOT NULL REFERENCES public.ticket_id_settings (id),
  scope_key text NOT NULL,
  last_value bigint NOT NULL DEFAULT 0,
  CONSTRAINT ticket_number_sequences_scope_key UNIQUE (settings_id, scope_key),
  CONSTRAINT ticket_number_sequences_last_value_check CHECK (last_value >= 0)
);
