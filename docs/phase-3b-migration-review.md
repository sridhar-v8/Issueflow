# Phase 3B migration review

This review describes the SQL before it was applied. The current record is `docs/phase-3b-completion.md`. The 16 migrations have since been applied, privilege and functional verification passed, and live concurrent-session verification is deferred.

The notes below are the pre-execution review of the SQL on `phase-3-database-implementation`. The branch includes the approved Phase 3A design at `6895d8a`. Application code and environment files were not changed for that review.

## Files

Migrations, in execution order:

1. `supabase/migrations/20261214140001_extensions_and_roles.sql`
2. `supabase/migrations/20261214140002_profiles.sql`
3. `supabase/migrations/20261214140003_permissions.sql`
4. `supabase/migrations/20261214140004_invitations.sql`
5. `supabase/migrations/20261214140005_clients.sql`
6. `supabase/migrations/20261214140006_master_data.sql`
7. `supabase/migrations/20261214140007_ticket_identity.sql`
8. `supabase/migrations/20261214140008_tickets.sql`
9. `supabase/migrations/20261214140009_comments.sql`
10. `supabase/migrations/20261214140010_audit.sql`
11. `supabase/migrations/20261214140011_helpers.sql`
12. `supabase/migrations/20261214140012_ticket_rpcs.sql`
13. `supabase/migrations/20261214140013_admin_rpcs.sql`
14. `supabase/migrations/20261214140014_ticket_field_trigger.sql`
15. `supabase/migrations/20261214140015_seeds.sql`
16. `supabase/migrations/20261214140016_privileges_and_rls.sql`

Verification, after the migrations:

- `supabase/verification/01_privileges.sql`
- `supabase/verification/02_functional.sql`

## Tables

23 tables. The earlier count of 22 was wrong; the names below were already the full set.

| # | Table |
| --- | --- |
| 1 | `roles` |
| 2 | `profiles` |
| 3 | `permission_definitions` |
| 4 | `role_permissions` |
| 5 | `user_permission_overrides` |
| 6 | `invitations` |
| 7 | `invitation_permission_overrides` |
| 8 | `clients` |
| 9 | `client_cs_users` |
| 10 | `services` |
| 11 | `severities` |
| 12 | `ticket_statuses` |
| 13 | `ticket_id_settings` |
| 14 | `ticket_number_sequences` |
| 15 | `tickets` |
| 16 | `ticket_comments` |
| 17 | `ticket_status_events` |
| 18 | `ticket_assignment_events` |
| 19 | `ticket_field_change_events` |
| 20 | `user_admin_events` |
| 21 | `user_role_change_events` |
| 22 | `role_permission_change_events` |
| 23 | `user_permission_override_change_events` |

## Functions

Helpers: `current_profile`, `has_permission`, `can_view_ticket`, `can_read_comment`, `can_create_comment`.

Ticket writes: `allocate_ticket_number` (internal), `create_ticket`, `update_ticket_status_and_assignment`, `reassign_ticket`. The status RPC also requires `tickets.assign` when the caller supplies a different assignee.

Admin writes: `require_admin_permission` (internal), `admin_provision_profile`, `admin_create_invitation`, `admin_set_invitation_status`, `admin_set_user_role`, `admin_set_account_status`, `admin_set_role_permission`, `admin_set_user_permission_override`, `admin_upsert_master_data`.

Triggers: `prevent_last_active_admin` on profile role or account-status changes, and `record_ticket_field_changes` on the five editable ticket columns. Every security-definer function sets `search_path` to empty.

## Policies

RLS is enabled and not forced. There are 24 policies, all for `authenticated`. The earlier count of 22 omitted the second ticket policy and the second comment policy.

- Select on reference data, profiles (self, `admin.users`, active users for assignment, or people on a visible ticket), permissions, invitations, clients, CS mappings, tickets (`can_view_ticket`), comments, and history.
- `tickets_update` allows field edits only with `tickets.edit`, ticket visibility, and a CS client mapping when the caller is CS.
- `ticket_comments_select` and `ticket_comments_insert` require visibility, the matching comment permission, and `author_id = auth.uid()` on insert.

`ticket_number_sequences` has RLS and no policy. There is no insert, update, or delete policy on tickets except the column-limited field update. History tables have select policies only.

## Privileges

`anon` and `PUBLIC` receive no table or function privileges. `authenticated` receives select on application tables, insert on `ticket_comments` only, and update on `issue_summary`, `description`, `client_id`, `service_id`, and `severity_id`. It can execute the public helpers, ticket RPCs, and admin RPCs. It cannot execute `allocate_ticket_number`, `require_admin_permission`, or the trigger functions.

`service_role` receives no select, insert, update, delete, or execute on these objects. Default privileges for the migration role in `public` are revoked for `anon`, `authenticated`, `service_role`, and `PUBLIC`. Schema usage is left in place so PostgREST can still see the schema. The function owner retains ownership and is the only writer for tickets, history, invitations, permissions, and master data, through the RPCs and triggers.

Seeds insert missing roles, permission definitions, the role-permission matrix (including explicit denies), severities, statuses, one ticket-ID setting, and the current-year counter at `0` only when that row is absent. Reruns do not update `allowed`, ticket-ID settings, or `last_value`.

## Status-to-assignee rules

The approved design does not set `requires_assignee` on every seed status. It says a status with that flag requires an active assignee of the configured role, and a status without that flag leaves `assigned_to` unchanged. The written examples set the flag for Assigned to Developer and for Reopened (any active Developer).

These seed rules are unchanged. Open does not require an assignee. Fixed, Resolved, and Closed do not require one and do not clear one.

| Status | Assignee required | Required role | Effect on the current assignee |
| --- | --- | --- | --- |
| Open | No | — | Kept. A new ticket is created with no assignee. |
| Assigned to QA | Yes | QA | Must be an active QA user after the call. |
| Assigned to Developer | Yes | Developer | Must be an active Developer after the call. |
| Fixed | No | — | Not required and not cleared. Fixed can have no assignee. If one is already set, it stays, including an inactive user. |
| Resolved | No | — | Same as Fixed. |
| Reopened | Yes | Developer | Must be an active Developer after the call. |
| Closed | No | — | Same as Fixed. |

Passing null to `update_ticket_status_and_assignment` means “keep the current assignee.” It does not clear `assigned_to`. `reassign_ticket` also requires an active user, so these RPCs cannot unassign a ticket. A ticket reaches Fixed, Resolved, or Closed with no assignee only when it had none already, such as a direct move from Open.

## Deviations for review

- `admin_provision_profile` is an addition. The service role cannot insert `profiles`, and the first Admin cannot call an RPC that requires an existing Admin. The first profile is still a direct insert by the migration owner, matching the approved provisioning rule. Later profiles go through this RPC with `admin.users`.
- Fixed, Resolved, and Closed can be saved with no assignee. A status change does not remove an assignee who is already set.
- If `auth.uid()` is null, the field-change trigger updates `updated_at` and does not write history. That covers owner maintenance, not a signed-in user.

## Branch ancestry

`phase-3-database-implementation` was originally created from `505cb91` (main after Phase 2), not from the Phase 3A branch. Commit `6895d8a` was not an ancestor. Its parent is `505cb91`, and it only adds `docs/phase-3a-database-design.md`, so the design file was absent from this branch.

The local branch has been fast-forwarded to `6895d8a`. That commit is now the branch tip, and the design document is in the working tree. The uncommitted migrations under `supabase/` are unchanged. `origin/phase-3-database-implementation` is still at `505cb91` because this correction was not pushed.

## Verification

Do not run these until the SQL is approved.

1. Apply the 16 migrations in the listed order as the migration owner.
2. Run `supabase/verification/01_privileges.sql`. It raises if history or ticket privileges, `service_role` grants, `allocate_ticket_number`, empty `search_path`, the comment insert policy, or the role seed are wrong. It does not change data.
3. Run `supabase/verification/02_functional.sql`. It rolls back. It covers CS mapping, CS visibility with and without All Tickets, QA assigned versus all tickets, a direct status jump, QA reopen, an inactive assignee with rollback, `resolved_at` and `closed_at`, the last Admin, comment read permissions, direct ticket insert and status update denied to `authenticated`, and seed rows left unchanged. Sequential ticket numbers are checked in that transaction. A true two-session race needs a separate check after approval, because a second connection would persist rows outside the rollback.

## Corrections from the SQL review

- A new assignee must be an active user even when the target status does not require an assignee. An inactive assignee already on the ticket can remain.
- Ticket creation rejects an inactive service when a service is supplied.
- Profile reads include active users for assignment and the people already attached to a visible ticket.
- The last-admin check locks active admin rows before counting.
- Profile emails are unique case-insensitively.
- Admin provisioning can complete an open invitation and copy its permission overrides.
- Invitation revoke, expiry, and resend go through `admin_set_invitation_status` and write an admin event.
- Unknown invitation permission keys fail instead of being skipped.
- Master-data updates fail when the target row is missing, and a status can clear `assignee_role_id`.
- Client mappings accept only users whose role is CS.
- Permission writes skip an audit row when the allowed value does not change.
- Privilege verification accepts the stored empty `search_path` value and checks the 23 tables, 24 policies, and status assignee seed.
- The functional script inserts comments as `authenticated` and rejects a forged author.

## Corrections after the SQL review

- QA and Developer assigned-ticket visibility now requires `tickets.view` and `tickets.tab.my`. All-ticket visibility requires `tickets.view` and `tickets.tab.all`. Admin visibility still follows `tickets.view` only. The CS rule is unchanged, and `tickets.tab.all` does not widen it.
- `admin_provision_profile` rejects an invitation whose role or intended account status does not match the call, so an inactive invitation cannot be onboarded as active. Overrides are still copied in the same transaction.
- Every `SECURITY DEFINER` function in migrations 2 and 11–14 revokes `PUBLIC`, `anon`, `authenticated`, and `service_role` immediately after it is created. Migration 16 still grants `authenticated` only the approved helpers and RPCs. `allocate_ticket_number`, `require_admin_permission`, and both trigger functions stay non-executable by those roles.
- `01_privileges.sql` checks all 23 tables for `service_role`, `PUBLIC`, and `anon` privileges, checks authenticated table and column privileges, and checks the approved function list.
- `02_functional.sql` selects tickets as `authenticated` for the My Tickets, All Tickets, denied-view, CS, and Admin cases, and checks invitation mismatch rollback.

## Remaining limitations

- Privilege and functional verification later passed on the hosted database. A hosted `auth.users` insert can still fail if that table requires columns the functional script does not set.
- `set_config('role', 'authenticated')` inside the functional script depends on the migration owner being allowed to assume that role.
- Two concurrent ticket-number allocations were not run. The functional script only checks sequential numbers, then rolls back. Live concurrent-session verification is deferred in `docs/phase-3b-completion.md`.
- `service_role` remains `BYPASSRLS` at the platform level. The protection is that these migrations grant it nothing.
- The first Admin profile is still inserted directly by the migration owner. Later profiles use `admin_provision_profile`.
- A field update with no `auth.uid()` does not write field history.
- Edge Functions for the Auth Admin API are outside these SQL files.

## Permission catalog check

`clients.access`, `dashboard.access`, and `reports.access` were not removed. The approved Phase 3A document lists them in the permission catalog and in the Phase 3B seed matrix, with the same defaults already in `20261214140015_seeds.sql`. That catalog has 18 keys, not 15. The client select policy still uses `clients.access`, and the other two keys are seed-only. No approved permission default was changed.

## Function privilege check

`01_privileges.sql` identifies each function by schema, name, and `pg_get_function_identity_arguments(oid)`, so an overload is a different function. It reads `pg_proc` through `aclexplode`, including a null ACL that still grants `PUBLIC`. `PUBLIC`, `anon`, and `service_role` must not be able to execute any security-definer function in `public`. `authenticated` must be able to execute these 16 signatures and no other security-definer function, including another overload:

- `public.current_profile()`
- `public.has_permission(text)`
- `public.can_view_ticket(uuid)`
- `public.can_read_comment(uuid)`
- `public.can_create_comment(uuid, text)`
- `public.create_ticket(text, text, uuid, uuid, uuid)`
- `public.update_ticket_status_and_assignment(uuid, uuid, uuid)`
- `public.reassign_ticket(uuid, uuid)`
- `public.admin_provision_profile(uuid, text, text, uuid, text, uuid)`
- `public.admin_create_invitation(text, text, uuid, text, timestamp with time zone, jsonb)`
- `public.admin_set_invitation_status(uuid, text)`
- `public.admin_set_user_role(uuid, uuid)`
- `public.admin_set_account_status(uuid, text)`
- `public.admin_set_role_permission(uuid, text, boolean)`
- `public.admin_set_user_permission_override(uuid, text, boolean)`
- `public.admin_upsert_master_data(text, jsonb)`

Execution, passing verification, and the deferred concurrency test are recorded in `docs/phase-3b-completion.md`. Status assignee rules were not changed.
