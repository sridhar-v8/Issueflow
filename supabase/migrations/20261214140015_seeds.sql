-- Phase 3B seeds. Inserts missing reference rows only.
-- Existing role_permissions, ticket ID settings, and sequence counters are not updated.

INSERT INTO public.roles (code, display_name, sort_order)
VALUES
  ('admin', 'Admin', 1),
  ('cs', 'CS', 2),
  ('qa', 'QA', 3),
  ('developer', 'Developer', 4)
ON CONFLICT (code) DO NOTHING;

INSERT INTO public.permission_definitions (key, display_name, description, category)
VALUES
  ('tickets.view', 'View tickets', 'View tickets allowed by visibility rules', 'tickets'),
  ('tickets.create', 'Create tickets', 'Create tickets', 'tickets'),
  ('tickets.edit', 'Edit tickets', 'Edit ticket fields', 'tickets'),
  ('tickets.change_status', 'Change status', 'Change status on an accessible ticket', 'tickets'),
  ('tickets.assign', 'Assign tickets', 'Set an assignee during a status change', 'assignment'),
  ('tickets.reassign', 'Reassign tickets', 'Change the assignee without a field edit', 'assignment'),
  ('tickets.tab.my', 'My Tickets', 'Open the My Tickets view', 'dashboard'),
  ('tickets.tab.all', 'All Tickets', 'Open the All Tickets view', 'dashboard'),
  ('comments.internal.read', 'Read internal comments', 'Read internal comments', 'comments'),
  ('comments.internal.create', 'Create internal comments', 'Create internal comments', 'comments'),
  ('comments.customer_facing.read', 'Read customer-facing comments', 'Read customer-facing comments', 'comments'),
  ('comments.customer_facing.create', 'Create customer-facing comments', 'Create customer-facing comments', 'comments'),
  ('clients.access', 'Client access', 'Use client records', 'clients'),
  ('dashboard.access', 'Dashboard access', 'Open the dashboard', 'dashboard'),
  ('reports.access', 'Reports access', 'Open reports', 'reports'),
  ('admin.users', 'Administer users', 'Invite users and change roles or account status', 'admin'),
  ('admin.permissions', 'Administer permissions', 'Change role defaults and user overrides', 'admin'),
  ('admin.config', 'Administer configuration', 'Manage master data and ticket ID settings', 'admin')
ON CONFLICT (key) DO NOTHING;

INSERT INTO public.role_permissions (role_id, permission_id, allowed)
SELECT r.id, d.id, seed.allowed
FROM (
  VALUES
    ('admin', 'tickets.view', true),
    ('admin', 'tickets.create', false),
    ('admin', 'tickets.edit', true),
    ('admin', 'tickets.change_status', true),
    ('admin', 'tickets.assign', true),
    ('admin', 'tickets.reassign', true),
    ('admin', 'tickets.tab.my', true),
    ('admin', 'tickets.tab.all', true),
    ('admin', 'comments.internal.read', true),
    ('admin', 'comments.internal.create', true),
    ('admin', 'comments.customer_facing.read', true),
    ('admin', 'comments.customer_facing.create', true),
    ('admin', 'clients.access', true),
    ('admin', 'dashboard.access', true),
    ('admin', 'reports.access', true),
    ('admin', 'admin.users', true),
    ('admin', 'admin.permissions', true),
    ('admin', 'admin.config', true),
    ('cs', 'tickets.view', true),
    ('cs', 'tickets.create', true),
    ('cs', 'tickets.edit', true),
    ('cs', 'tickets.change_status', true),
    ('cs', 'tickets.assign', true),
    ('cs', 'tickets.reassign', true),
    ('cs', 'tickets.tab.my', true),
    ('cs', 'tickets.tab.all', false),
    ('cs', 'comments.internal.read', true),
    ('cs', 'comments.internal.create', true),
    ('cs', 'comments.customer_facing.read', true),
    ('cs', 'comments.customer_facing.create', true),
    ('cs', 'clients.access', true),
    ('cs', 'dashboard.access', true),
    ('cs', 'reports.access', false),
    ('cs', 'admin.users', false),
    ('cs', 'admin.permissions', false),
    ('cs', 'admin.config', false),
    ('qa', 'tickets.view', true),
    ('qa', 'tickets.create', false),
    ('qa', 'tickets.edit', true),
    ('qa', 'tickets.change_status', true),
    ('qa', 'tickets.assign', true),
    ('qa', 'tickets.reassign', true),
    ('qa', 'tickets.tab.my', true),
    ('qa', 'tickets.tab.all', false),
    ('qa', 'comments.internal.read', true),
    ('qa', 'comments.internal.create', true),
    ('qa', 'comments.customer_facing.read', true),
    ('qa', 'comments.customer_facing.create', true),
    ('qa', 'clients.access', false),
    ('qa', 'dashboard.access', true),
    ('qa', 'reports.access', false),
    ('qa', 'admin.users', false),
    ('qa', 'admin.permissions', false),
    ('qa', 'admin.config', false),
    ('developer', 'tickets.view', true),
    ('developer', 'tickets.create', false),
    ('developer', 'tickets.edit', true),
    ('developer', 'tickets.change_status', true),
    ('developer', 'tickets.assign', true),
    ('developer', 'tickets.reassign', true),
    ('developer', 'tickets.tab.my', true),
    ('developer', 'tickets.tab.all', false),
    ('developer', 'comments.internal.read', true),
    ('developer', 'comments.internal.create', true),
    ('developer', 'comments.customer_facing.read', true),
    ('developer', 'comments.customer_facing.create', true),
    ('developer', 'clients.access', false),
    ('developer', 'dashboard.access', true),
    ('developer', 'reports.access', false),
    ('developer', 'admin.users', false),
    ('developer', 'admin.permissions', false),
    ('developer', 'admin.config', false)
) AS seed(role_code, permission_key, allowed)
JOIN public.roles AS r ON r.code = seed.role_code
JOIN public.permission_definitions AS d ON d.key = seed.permission_key
WHERE NOT EXISTS (
  SELECT 1
  FROM public.role_permissions AS existing
  WHERE existing.role_id = r.id
    AND existing.permission_id = d.id
);

INSERT INTO public.severities (code, display_name, sort_order)
VALUES
  ('critical', 'Critical', 1),
  ('high', 'High', 2),
  ('medium', 'Medium', 3),
  ('low', 'Low', 4)
ON CONFLICT (code) DO NOTHING;

INSERT INTO public.ticket_statuses (
  code, display_name, sort_order, requires_assignee, assignee_role_id
)
SELECT seed.code, seed.display_name, seed.sort_order, seed.requires_assignee, r.id
FROM (
  VALUES
    ('open', 'Open', 1::smallint, false, NULL::text),
    ('assigned_qa', 'Assigned to QA', 2::smallint, true, 'qa'),
    ('assigned_developer', 'Assigned to Developer', 3::smallint, true, 'developer'),
    ('fixed', 'Fixed', 4::smallint, false, NULL::text),
    ('resolved', 'Resolved', 5::smallint, false, NULL::text),
    ('reopened', 'Reopened', 6::smallint, true, 'developer'),
    ('closed', 'Closed', 7::smallint, false, NULL::text)
) AS seed(code, display_name, sort_order, requires_assignee, role_code)
LEFT JOIN public.roles AS r ON r.code = seed.role_code
WHERE NOT EXISTS (
  SELECT 1 FROM public.ticket_statuses AS existing WHERE existing.code = seed.code
);

INSERT INTO public.ticket_id_settings (
  prefix, include_year, year_format, sequence_padding, separator,
  format_template, reset_sequence_each_year, is_active
)
SELECT
  'IF', true, 'YYYY', 6, '-',
  '{prefix}{sep}{year}{sep}{sequence}', true, true
WHERE NOT EXISTS (SELECT 1 FROM public.ticket_id_settings);

INSERT INTO public.ticket_number_sequences (settings_id, scope_key, last_value)
SELECT s.id, to_char(pg_catalog.now(), s.year_format), 0
FROM public.ticket_id_settings AS s
WHERE s.is_active
  AND NOT EXISTS (
    SELECT 1
    FROM public.ticket_number_sequences AS seq
    WHERE seq.settings_id = s.id
      AND seq.scope_key = to_char(pg_catalog.now(), s.year_format)
  );
