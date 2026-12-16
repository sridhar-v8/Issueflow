-- Phase 3B: invitations. Invitation status is separate from account status.

CREATE TABLE IF NOT EXISTS public.invitations (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  email text NOT NULL,
  full_name text NOT NULL,
  role_id uuid NOT NULL REFERENCES public.roles (id),
  invite_status text NOT NULL DEFAULT 'invite_sent',
  intended_account_status text NOT NULL DEFAULT 'active',
  token_hash text,
  expires_at timestamptz,
  sent_at timestamptz,
  onboarded_at timestamptz,
  revoked_at timestamptz,
  profile_id uuid REFERENCES public.profiles (id),
  created_by uuid NOT NULL REFERENCES public.profiles (id),
  CONSTRAINT invitations_status_check CHECK (
    invite_status IN ('invite_sent', 'onboarded', 'invite_expired', 'invite_revoked')
  ),
  CONSTRAINT invitations_intended_status_check CHECK (
    intended_account_status IN ('active', 'inactive')
  )
);

CREATE INDEX IF NOT EXISTS invitations_email_status_idx
  ON public.invitations (email, invite_status);

CREATE UNIQUE INDEX IF NOT EXISTS invitations_one_open_email_idx
  ON public.invitations (lower(email))
  WHERE invite_status = 'invite_sent';

CREATE TABLE IF NOT EXISTS public.invitation_permission_overrides (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  invitation_id uuid NOT NULL REFERENCES public.invitations (id) ON DELETE CASCADE,
  permission_id uuid NOT NULL REFERENCES public.permission_definitions (id),
  allowed boolean NOT NULL,
  CONSTRAINT invitation_permission_overrides_key UNIQUE (invitation_id, permission_id)
);
