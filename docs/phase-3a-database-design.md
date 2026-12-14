# IssueFlow — Phase 3A Database Design (living document)

**Status:** Awaiting approval before Phase 3B (migrations).  
**Scope:** Design and requirements only. No SQL migrations, no database objects, no application code changes in this phase.

**Repository context (Phases 1–2):** React + TypeScript + Vite; branding in `src/config/app.ts`; Supabase browser client in `src/lib/supabase/client.ts`; env validation in `src/config/env.ts`. No domain tables in code yet. Table and column names remain product-neutral (no “IssueFlow” in identifiers).

**Document revision:** Phase 3A **approval-ready** — dashboard permissions via `role_permissions` / `user_permission_overrides`; finalized QA/Dev visibility; comment permissions; Admin master-data CRUD; technical RPC/RLS clarifications retained.

---

## 1. Database architecture

| Principle | Decision |
|-----------|----------|
| Identity | **Supabase Auth** (`auth.users`) for credentials only; **no passwords** in `public` tables |
| Application user | One `profiles` row per `auth.users.id` |
| Organization | Single organization initially; optional future `organization_id` without renames |
| Keys | UUID primary keys; human-readable `ticket_number` as separate unique business key |
| Permissions | Catalog + **role defaults** + **user overrides** for **application features and ticket visibility** — not for status selection |
| Status control | **Status master data only** (`ticket_statuses`). Any user who may access a ticket may set any **active** status. **No workflow transition graph.** **No role-based status permissions.** |
| Assignee validation | When target status has `requires_assignee = true`, an appropriate **active** assignee must be supplied (role filter per status definition) |
| Assignment | Single `assigned_to` per ticket; separate from status; history in assignment events |
| CS visibility | **RLS:** `created_by = auth.uid()` **and** client mapped in `client_cs_users` |
| Ticket numbers | Admin-configurable format; concurrency-safe sequences; existing numbers immutable |
| History | Append-only audit; deactivation does not delete history |
| Status/assignment writes | **Single transaction** via `SECURITY DEFINER` RPC (validate → update ticket → insert events); rollback on failure |
| Privileged Admin ops | **Supabase Edge Functions** (service role server-side only); never expose service-role key in frontend |
| Last active Admin | **Database enforcement** (trigger or equivalent) on deactivate/demote |
| Enforcement | **RLS + RPC + security definer functions**; UI mirrors rules, does not replace them |

---

## 2. Table list (summary)

| Table | Purpose |
|-------|---------|
| `roles` | Admin, CS, QA, Developer |
| `profiles` | App user linked to Auth |
| `permission_definitions` | Feature/visibility permission catalog |
| `role_permissions` | Role defaults |
| `user_permission_overrides` | Per-user overrides |
| `invitations` | Admin-controlled onboarding |
| `invitation_permission_overrides` | Overrides before onboard |
| `clients` | Customer organizations (no login) |
| `client_cs_users` | CS ↔ client mapping |
| `services` | Module master |
| `severities` | Severity master |
| `ticket_statuses` | Status master + assignee rules per status |
| `ticket_id_settings` | Configurable ticket ID format |
| `ticket_number_sequences` | Per-settings scope counters (many rows per settings) |
| `tickets` | Core ticket records |
| `ticket_comments` | Internal / customer-facing comments |
| `ticket_status_events` | Status history |
| `ticket_assignment_events` | Assignment history |
| `ticket_field_change_events` | Field edits |
| `user_admin_events` | Invites, activation, Admin actions |
| `user_role_change_events` | Role changes |
| `role_permission_change_events` | Role default permission changes |
| `user_permission_override_change_events` | User override changes |

**Removed from design (do not implement in Phase 3B unless requirements change):**

- `ticket_status_transitions` and any transition-role tables  
- `role_status_permissions`, `user_status_permission_overrides`, `invitation_status_permission_overrides`  
- Per-status permission keys (e.g. `tickets.status.select.closed`)  
- `system_setup` / complicated first-Admin wizard tables  

---

## 3. Table definitions

### 3.1 `roles`

| Column | Type | Notes |
|--------|------|--------|
| `id` | `uuid` | PK |
| `code` | `text` | UNIQUE: `admin`, `cs`, `qa`, `developer` |
| `display_name` | `text` | |
| `sort_order` | `smallint` | |

### 3.2 `profiles`

| Column | Type | Notes |
|--------|------|--------|
| `id` | `uuid` | PK, FK → `auth.users(id)` ON DELETE RESTRICT |
| `email` | `text` | UNIQUE, company email |
| `full_name` | `text` | NOT NULL after onboard |
| `role_id` | `uuid` | FK → `roles`, NOT NULL |
| `account_status` | `text` | CHECK: `active`, `inactive` |
| `created_at` | `timestamptz` | |
| `updated_at` | `timestamptz` | |
| `deactivated_at` | `timestamptz` | nullable |
| `deactivated_by` | `uuid` | FK → `profiles`, nullable |

**Indexes:** UNIQUE (`email`); (`role_id`); partial index WHERE `account_status = 'active'` (assignment dropdowns).

**Login gate:** After Auth success, load profile + role; deny app access unless `account_status = 'active'`.

### 3.3 Permissions (features and visibility only)

#### `permission_definitions`

| Column | Type | Notes |
|--------|------|--------|
| `id` | `uuid` | PK |
| `key` | `text` | UNIQUE |
| `display_name` | `text` | |
| `description` | `text` | |
| `category` | `text` | `tickets`, `assignment`, `comments`, `clients`, `dashboard`, `reports`, `admin` |

**Permission catalog (no status-specific or per-status keys):**

| Area | Keys |
|------|------|
| Tickets | `tickets.view`, `tickets.create`, `tickets.edit`, `tickets.change_status`, `tickets.tab.my`, `tickets.tab.all` |
| Assignment | `tickets.assign`, `tickets.reassign` |
| Comments | `comments.internal.read`, `comments.internal.create`, `comments.customer_facing.read`, `comments.customer_facing.create` |
| Clients (app use) | `clients.access` |
| Dashboard / reports | `dashboard.access`, `reports.access` |
| Admin | `admin.users`, `admin.permissions`, `admin.config` (users, permissions, master data, ticket ID settings) |

- `tickets.edit` — edit ticket fields (single permission; **no** field-level permission keys).
- `tickets.change_status` — may change status on tickets the user can access; **any active status** allowed (not restricted by role or status permission).
- Tab keys control **UI sections**; row access still enforced by RLS (§7).

#### `role_permissions` / `user_permission_overrides`

Same structure as prior design. UNIQUE (`role_id`, `permission_id`) and (`user_id`, `permission_id`).

**Effective permission:**

```text
IF override row exists THEN override.allowed
ELSE role_permissions.allowed
```

### 3.4 Invitations and onboarding

#### `invitations`

| Column | Type | Notes |
|--------|------|--------|
| `id` | `uuid` | PK |
| `email` | `text` | Authorized company email |
| `full_name` | `text` | |
| `role_id` | `uuid` | FK → `roles` |
| `invite_status` | `text` | `invite_sent`, `onboarded`, `invite_expired`, `invite_revoked` |
| `intended_account_status` | `text` | Usually `active` at onboard |
| `token_hash` | `text` | |
| `expires_at` | `timestamptz` | |
| `sent_at` | `timestamptz` | |
| `onboarded_at` | `timestamptz` | |
| `revoked_at` | `timestamptz` | |
| `profile_id` | `uuid` | FK → `profiles`, set when onboarded |
| `created_by` | `uuid` | FK → `profiles` (Admin) |

**Invitation status** is independent of **`profiles.account_status`**.

#### `invitation_permission_overrides`

Copies to `user_permission_overrides` on onboard (feature/visibility only).

### 3.5 Clients and CS mapping

#### `clients`

| Column | Type |
|--------|------|
| `id` | `uuid` PK |
| `name` | `text` NOT NULL |
| `code` | `text` UNIQUE nullable |
| `is_active` | `boolean` |
| `created_at`, `updated_at` | `timestamptz` |

Clients do **not** authenticate or create tickets.

#### `client_cs_users`

| Column | Type |
|--------|------|
| `client_id` | `uuid` FK |
| `user_id` | `uuid` FK → `profiles` (CS) |
| `assigned_at` | `timestamptz` |
| `assigned_by` | `uuid` FK → `profiles` |

PK (`client_id`, `user_id`). Index on `user_id`.

### 3.6 Master data

#### `services`, `severities`

UUID PK, `code`, `display_name`, `sort_order`, `is_active`. Historical tickets keep FK when master deactivated.

#### `ticket_statuses`

Admin-manageable master list (create/edit/deactivate via `admin.config`; historical tickets keep FK).

| Column | Type | Notes |
|--------|------|--------|
| `id` | `uuid` | PK |
| `code` | `text` | UNIQUE |
| `display_name` | `text` | |
| `sort_order` | `smallint` | |
| `is_active` | `boolean` | Inactive statuses hidden from pickers; existing FKs on tickets unchanged |
| `requires_assignee` | `boolean` | If true, status update must include valid `assigned_to` |
| `assignee_role_id` | `uuid` | FK → `roles`, nullable — filters assignment dropdown (e.g. QA status → QA users, Dev status → developers) |

**Seed status codes:** `open`, `assigned_qa`, `assigned_developer`, `fixed`, `resolved`, `reopened`, `closed`.

**Seed severities:** `critical`, `high`, `medium`, `low`.

### 3.7 Ticket ID configuration

#### `ticket_id_settings`

| Column | Type | Notes |
|--------|------|--------|
| `id` | `uuid` | PK |
| `prefix` | `text` | e.g. `IF` |
| `include_year` | `boolean` | |
| `year_format` | `text` | e.g. `YYYY` |
| `sequence_padding` | `smallint` | e.g. `6` |
| `separator` | `text` | e.g. `-` |
| `format_template` | `text` | e.g. `{prefix}{sep}{year}{sep}{sequence}` |
| `reset_sequence_each_year` | `boolean` | |
| `is_active` | `boolean` | One active config for new tickets |
| `updated_at` | `timestamptz` | |
| `updated_by` | `uuid` | FK → `profiles` (Admin who last changed settings) |

#### `ticket_number_sequences`

Many sequence rows per settings record (per scope).

| Column | Type | Notes |
|--------|------|--------|
| `id` | `uuid` | PK |
| `settings_id` | `uuid` | FK → `ticket_id_settings` |
| `scope_key` | `text` | e.g. `global` or `2026` when yearly reset |
| `last_value` | `bigint` | |

**Constraints:** UNIQUE (`settings_id`, `scope_key`).

**Generation:** Transaction locks the matching sequence row, increments, formats using **active** `ticket_id_settings`. Existing `tickets.ticket_number` never rewritten when settings change.

### 3.8 `tickets`

| Column | Type | Notes |
|--------|------|--------|
| `id` | `uuid` | PK |
| `ticket_number` | `text` | UNIQUE NOT NULL |
| `issue_summary` | `text` | NOT NULL |
| `description` | `text` | Optional |
| `client_id` | `uuid` | FK NOT NULL |
| `service_id` | `uuid` | FK nullable |
| `severity_id` | `uuid` | FK NOT NULL |
| `status_id` | `uuid` | FK NOT NULL — initial **`open`** on create |
| `assigned_to` | `uuid` | FK → `profiles`, nullable |
| `created_by` | `uuid` | FK → `profiles` NOT NULL — **Reported By** (logged-in creator) |
| `created_at` | `timestamptz` | |
| `updated_at` | `timestamptz` | |
| `closed_at` | `timestamptz` | **Reporting:** see §10.1 — latest entry into `closed`; cleared when leaving |
| `resolved_at` | `timestamptz` | **Reporting:** see §10.1 — latest entry into `resolved`; cleared when leaving |
| `first_assigned_at` | `timestamptz` | First time `assigned_to` set |
| `reopened_count` | `integer` | Increment when status changes to `reopened` |

**Explicitly out of scope (not on ticket):** Environment, Reproduction Steps, Actual Result.

**Creation rules:**

- **Only CS users** create tickets (`tickets.create` seeded for CS; others denied unless Admin override).
- Internal CS process; clients do not log in.
- Client mandatory; creator must be mapped to client (CS).
- Severity mandatory; description optional.

**Indexes:** (`created_by`, `client_id`); (`assigned_to`); (`status_id`); (`client_id`); (`created_at`); (`updated_at`).

### 3.9 Comments and audit

#### `ticket_comments`

| Column | Type |
|--------|------|
| `id` | `uuid` PK |
| `ticket_id` | `uuid` FK |
| `author_id` | `uuid` FK |
| `body` | `text` |
| `visibility` | `text` CHECK (`internal`, `customer_facing`) |
| `created_at` | `timestamptz` |

**Comment access (RLS):** Enforce the four comment permissions (§6) together with `can_view_ticket(ticket_id)`. Clients do not authenticate; comments are internal-only features.

#### Event tables (append-only)

| Table | Payload |
|-------|---------|
| `ticket_status_events` | `ticket_id`, `actor_id`, `from_status_id`, `to_status_id`, `created_at` |
| `ticket_assignment_events` | `ticket_id`, `actor_id`, `from_assignee_id`, `to_assignee_id`, `created_at` |
| `ticket_field_change_events` | `ticket_id`, `actor_id`, `field_name`, `old_value`, `new_value`, `created_at` |
| `user_admin_events` | invite / activate / deactivate / user created |
| `user_role_change_events` | `user_id`, `old_role_id`, `new_role_id`, `changed_by`, `created_at` |
| `role_permission_change_events` | role permission deltas |
| `user_permission_override_change_events` | user override deltas |

---

## 4. Authentication and initial Admin

| Rule | Design |
|------|--------|
| Common login page | All roles: company email + password via Supabase Auth |
| No public registration | Disable public sign-up; only Admin-authorized users |
| Initial Admin | **Provision first Admin directly in Supabase Auth** + matching `profiles` row (`role = admin`, `active`) — no multi-step setup tables |
| Additional users | Admin authorizes via **trusted server-side** flow (see §4.1) |
| Unauthorized login | No profile or inactive → no app data (RLS + app guard) |
| Passwords | Never in `public` tables |
| Post-login | Load profile, role, permissions; route to role-appropriate dashboard (application layer) |
| At least one active Admin | **Database-level protection** (§4.2); UI may duplicate messaging but is not sufficient alone |

### 4.1 Privileged operations (Edge Functions)

The following **must not** use the browser anon key or service-role key in frontend code:

- Creating Auth users (including additional Admins after the initial provisioned Admin).
- Sending, resending, or revoking invitations (when tied to Auth invite or user creation).
- Any operation requiring the **Supabase service role**.

**Design:** Admin UI calls **Supabase Edge Functions** (or equivalent trusted server-side layer) that:

1. Verify the caller is an **active Admin** with `admin.users` (and related permissions).
2. Perform Auth Admin API work with the **service role** stored only in Edge Function secrets.
3. Mutate `public` tables (`profiles`, `invitations`, permission overrides) in the same server transaction where appropriate.
4. Write `user_admin_events` audit rows.

Frontend uses only the **anon** key and the user’s session JWT. **Never** embed `SUPABASE_SERVICE_ROLE_KEY` in Vite env exposed to the client.

### 4.2 Last active Admin (database safeguard)

**Requirement:** Prevent deactivation or role demotion that would leave **zero** active users with `roles.code = 'admin'`.

**Phase 3B implementation (design):**

- `BEFORE UPDATE` trigger on `profiles` (or `SECURITY DEFINER` function used for all deactivate/demote paths) that:
  - Counts profiles where `account_status = 'active'` and role is `admin`.
  - **Rejects** the update if the change would reduce that count to zero (deactivating the last active Admin, or changing the last active Admin’s role away from `admin`).
- Applies to direct SQL as well as application paths.
- Complement with Edge Function checks for clearer error messages; **do not rely on UI alone**.

---

## 5. User invitation and Admin user management

**Admin invite / add user:**

- Full name, company email, role, account access status, role defaults (automatic), individual **feature** permission overrides (optional).
- Resend / revoke invitations; audit in `user_admin_events`.

**After onboard:**

- Admin may change role → `profiles.role_id`; **preserve** `user_permission_overrides`; recompute effective permissions; log `user_role_change_events`.
- Admin may deactivate → `inactive`; user cannot log in or read/write app data; historical tickets/comments/events and **past** assignment records unchanged; exclude from **new** assignment dropdowns (§5.1).

### 5.1 Deactivated users and current assignees

| Rule | Behavior |
|------|----------|
| Historical data | `ticket_assignment_events`, `ticket_status_events`, comments, and `tickets.assigned_to` pointing at an inactive user **remain as-is** for audit and reporting |
| New assignment | `assigned_to` may only be set to profiles with `account_status = 'active'` |
| Ticket currently assigned to inactive user | **Allowed to remain** on the ticket row until someone changes it |
| Assignment-required status update | If target status has `requires_assignee = true`, RPC **must reject** when `tickets.assigned_to` is null **or** points to an **inactive** profile, until the caller supplies a new **active** assignee (same transaction) |

Non-assignment-required status changes may still be permitted while assignee is inactive (product may warn in UI); assignment-required moves **require** an active assignee.

---

## 6. Permission model (final)

All capability and dashboard access uses **`permission_definitions`** + **`role_permissions`** + **`user_permission_overrides`**.

- Explicit override `true` → allow; explicit `false` → deny; no override row → inherit role default.
- Admin may change defaults per role and per user without affecting other users in the same role.
- **Not used:** status-specific permissions, workflow transitions, or hardcoded role-only All Tickets logic in the application layer.
- **Status picker:** all **active** statuses for any user with `tickets.change_status` on an accessible ticket.

### 6.1 Final permission matrix (Phase 3B seed defaults)

| Permission | Admin | CS | QA | Developer |
|------------|:-----:|:--:|:--:|:---------:|
| `tickets.view` | ✓ | ✓ | ✓ | ✓ |
| `tickets.create` | —* | ✓ | ✗ | ✗ |
| `tickets.edit` | ✓ | ✓ | ✓ | ✓ |
| `tickets.change_status` | ✓ | ✓ | ✓ | ✓ |
| `tickets.assign` | ✓ | ✓ | ✓ | ✓ |
| `tickets.reassign` | ✓ | ✓ | ✓ | ✓ |
| `tickets.tab.my` | ✓ | ✓ | ✓ | ✓ |
| `tickets.tab.all` | ✓ | ✗ | ✗ | ✗ |
| `comments.internal.read` | ✓ | ✓ | ✓ | ✓ |
| `comments.internal.create` | ✓ | ✓ | ✓ | ✓ |
| `comments.customer_facing.read` | ✓ | ✓ | ✓ | ✓ |
| `comments.customer_facing.create` | ✓ | ✓ | ✓ | ✓ |
| `clients.access` | ✓ | ✓ | ✗ | ✗ |
| `dashboard.access` | ✓ | ✓ | ✓ | ✓ |
| `reports.access` | ✓ | ✗ | ✗ | ✗ |
| `admin.users` | ✓ | ✗ | ✗ | ✗ |
| `admin.permissions` | ✓ | ✗ | ✗ | ✗ |
| `admin.config` | ✓ | ✗ | ✗ | ✗ |

\*Admin may receive `tickets.create` via override if needed; default deny.

Admin enables **My Tickets** / **All Tickets** per role or per user via `tickets.tab.my` and `tickets.tab.all` overrides. QA/Developer **All Tickets** default is **deny**; Admin may grant per role or individual.

All ticket mutations still require passing **RLS** `can_view_ticket` for that row.

### 6.2 Admin master-data management (`admin.config`)

Admin manages (with `is_active` / deactivation, history-preserving FKs):

- Clients and **client-to-CS** mappings (`clients`, `client_cs_users`)
- Services/modules (`services`)
- Severities (`severities`)
- Ticket statuses (`ticket_statuses` — including `requires_assignee`, `assignee_role_id`)
- Ticket ID configuration (`ticket_id_settings`, `ticket_number_sequences`)
- Users, roles, invitations, and permission defaults/overrides (`admin.users`, `admin.permissions`)

---

## 7. Ticket visibility and dashboard (database-enforced)

Visibility is **never** inferred from role code alone in application logic. Use **`has_permission`** + **`can_view_ticket`**.

### 7.1 Row-level rules (`can_view_ticket`)

| Role | Rule |
|------|------|
| **Admin** | Active Admin with `tickets.view` → **all tickets**. |
| **CS** | **Always** both: `tickets.created_by = auth.uid()` **and** `EXISTS client_cs_users` for `(ticket.client_id, auth.uid())`. **`tickets.tab.all` does not widen CS row access.** |
| **QA** | If `has_permission('tickets.view')` **and** `has_permission('tickets.tab.all')` → **all tickets**. Else if `tickets.view` → only tickets where `assigned_to = auth.uid()` (My Tickets scope). |
| **Developer** | Same pattern as QA. |

**CS example:** Client ABC mapped to CS-1 and CS-2. Ticket created by CS-1 for ABC → visible only to CS-1, even if CS-2 has All Tickets override.

### 7.2 Dashboard tabs (UI + permission gates)

| Tab | Permission | Ticket rows shown |
|-----|------------|-------------------|
| **My Tickets** | `tickets.tab.my` | QA/Developer: `assigned_to = auth.uid()` (intersect `can_view_ticket`). CS: tickets matching **CS row rule** (creator + client map). Admin: typically all assignable/filter views (product UI). |
| **All Tickets** | `tickets.tab.all` | Only if permission granted. QA/Developer: **all tickets** allowed by §7.1 when `tickets.tab.all` is true. CS: tab may be hidden or empty by policy — **RLS still applies CS restriction** if ever shown. |

Do **not** hardcode “QA sees all tickets because role = qa”. Grant `tickets.tab.all` explicitly via role or override.

### 7.3 RLS implementation notes

- `SELECT` on `tickets` uses `can_view_ticket(id)`.
- `ticket_comments` `SELECT`/`INSERT` requires `can_view_ticket` plus the relevant `comments.*` permission and matching `visibility`.
- Edge Functions and RPCs re-check the same helpers.

---

## 8. Status and assignment (final rules)

### 8.1 Atomic updates (RPC / transaction)

Status changes and assignment changes that are part of the same user action **must** run in **one database transaction** via a **secure RPC** (e.g. `update_ticket_status_and_assignment(...)`), implemented as `SECURITY DEFINER` with explicit authorization checks:

1. Verify caller is **active** and authorized (`can_view_ticket`, `tickets.change_status`, and assign permissions as applicable).
2. Load current ticket row (lock row `FOR UPDATE` if needed for concurrency).
3. Validate target `status_id` exists and `ticket_statuses.is_active = true`.
4. Validate assignee rules for **target** status (§8.2), including **inactive current assignee** rule (§5.1).
5. Compute reporting timestamp updates (§10.1).
6. **Update** `tickets` (`status_id`, `assigned_to`, `updated_at`, `resolved_at`, `closed_at`, `reopened_count`, `first_assigned_at` as needed).
7. **Insert** `ticket_status_events` when status changed.
8. **Insert** `ticket_assignment_events` when assignee changed.
9. **Commit**; on any validation failure, **rollback** — no partial ticket update without matching history.

Standalone reassignment (no status change) should use a separate RPC with the same transactional pattern (update + assignment event only).

**RLS note:** Prefer routing sensitive ticket status/assignee mutations through RPC; policies may **restrict direct client UPDATE** on `status_id` / `assigned_to` to force the RPC path (Phase 5).

### 8.2 Status selection (business rules unchanged)

1. User may set **any active** status — **direct** change; **no** transition table; **no** role-based status restrictions.
2. Every status change is recorded in `ticket_status_events` (from, to, actor, timestamp).

### 8.3 Assignee validation

When `ticket_statuses.requires_assignee = true` for the **selected** status:

- `assigned_to` must be non-null after the operation.
- Assignee profile must be `account_status = 'active'`.
- If `assignee_role_id` is set, assignee’s `role_id` must match.
- If current `assigned_to` is inactive, caller must provide a new active assignee in the **same RPC call** for assignment-required statuses.

When `requires_assignee = false`, assignee may remain unchanged (including an inactive assignee on the row until explicitly changed).

**QA reopening:** Status `reopened`; assignee may be **any active Developer**; history records prior and new assignee.

### 8.4 Assignment vs field edit

- Field edits do **not** silently change `assigned_to`.
- Inactive users never appear in assignment dropdowns.

---

## 9. RLS considerations (Phase 5 preview)

| Helper | Purpose |
|--------|---------|
| `current_profile()` | Active profile for `auth.uid()` or NULL |
| `has_permission(key)` | Effective feature permission |
| `can_view_ticket(ticket_id)` | Row visibility per §7.1 |
| `can_read_comment(comment_row)` | `can_view_ticket` + read permission for `visibility` |
| `can_create_comment(ticket_id, visibility)` | `can_view_ticket` + create permission for `visibility` |
| `can_modify_ticket(ticket_id)` | View + edit permission |
| `update_ticket_status_and_assignment(...)` | Primary mutation path; runs all checks inside one transaction (§8.1) |

**Not used:** transition checks, role-status permission checks.

| Table | Policy direction |
|-------|------------------|
| `profiles` | Self read; Admin manage; deactivate/demote uses last-Admin trigger (§4.2) |
| `tickets` | SELECT/INSERT/UPDATE per visibility and permissions |
| `ticket_comments` | SELECT/INSERT per §7.3 |
| `ticket_*_events` | Insert when user can modify ticket; select when user can view ticket |
| Master data tables | Read authenticated where needed; write via `admin.config` |
| `invitations` | Admin only |
| `ticket_id_settings` | Read authenticated; write Admin |
| Inactive users | No access to mutable app data |

---

## 10. Audit and reporting

**History:** status, assignee, field updates, comments, invites, activation/deactivation, role changes, permission changes.

**Authoritative audit for status timing:** `ticket_status_events` retains **every** transition with `created_at`. Denormalized columns on `tickets` are for convenient reporting queries.

### 10.1 Reporting timestamp rules (`tickets` columns)

Applied inside the status/assignment RPC when `status_id` changes:

| Column | Rule |
|--------|------|
| `resolved_at` | Set to **transaction timestamp** when new status code is `resolved` — records **most recent** entry into Resolved. |
| `resolved_at` clear | Set to **NULL** when new status code is **not** `resolved` (leaving Resolved). |
| `closed_at` | Set to **transaction timestamp** when new status code is `closed` — **most recent** entry into Closed. |
| `closed_at` clear | Set to **NULL** when new status code is **not** `closed` (leaving Closed). |
| `reopened_count` | Increment by 1 each time status changes **to** `reopened` (unchanged when leaving Reopened). |
| `first_assigned_at` | Set once when `assigned_to` first becomes non-null; never cleared. |

Past visits to Resolved/Closed remain reconstructible from `ticket_status_events` even after `resolved_at` / `closed_at` are cleared on departure.

**Other metrics:** aging basis and resolution-interval analytics are **deferred** (§12).

---

## 11. ER diagram (Mermaid)

```mermaid
erDiagram
  auth_users ||--|| profiles : id
  roles ||--o{ profiles : role_id
  roles ||--o{ role_permissions : role_id
  permission_definitions ||--o{ role_permissions : permission_id
  profiles ||--o{ user_permission_overrides : user_id
  permission_definitions ||--o{ user_permission_overrides : permission_id
  invitations ||--o{ invitation_permission_overrides : invitation_id
  roles ||--o{ invitations : role_id
  profiles ||--o{ invitations : created_by
  clients ||--o{ client_cs_users : client_id
  profiles ||--o{ client_cs_users : user_id
  profiles ||--o{ ticket_id_settings : updated_by
  ticket_id_settings ||--o{ ticket_number_sequences : settings_id
  clients ||--o{ tickets : client_id
  services ||--o{ tickets : service_id
  severities ||--o{ tickets : severity_id
  ticket_statuses ||--o{ tickets : status_id
  profiles ||--o{ tickets : created_by
  profiles ||--o{ tickets : assigned_to
  tickets ||--o{ ticket_comments : ticket_id
  tickets ||--o{ ticket_status_events : ticket_id
  tickets ||--o{ ticket_assignment_events : ticket_id
  tickets ||--o{ ticket_field_change_events : ticket_id
  roles ||--o{ ticket_statuses : assignee_role_id
```

---

## 12. Deferred decisions (post–Phase 3B / product)

1. **Reporting metrics and SLA definitions** — resolution-interval start/end for analytics, aging clock per status vs created date (denormalized `resolved_at` / `closed_at` behavior is defined in §10.1).
2. **Company email domain restrictions** for invitations (single allowed domain vs any company email).
3. **Password recovery and account lockout policy** — self-service reset vs Admin-only via Edge Function.

---

## 13. Resolved decisions (reflected in this document)

| Topic | Decision |
|-------|----------|
| Status selection | All roles may select any active status on accessible tickets; no workflow transitions |
| Status permissions | No role or user status override tables |
| Status history | Always recorded with actor and timestamps |
| Assignee validation | Per `ticket_statuses.requires_assignee` / `assignee_role_id` |
| CS visibility | Creator **and** client mapping (both required) |
| Ticket creation | CS only; client required; optional description; no Environment / Reproduction / Actual Result |
| Reported By | `created_by` = logged-in user |
| Initial status | `open` |
| Auth | Supabase only; no public registration; straightforward Admin provisioning |
| Initial Admin | Create in Supabase Auth + profile; no complex setup subsystem |
| Roles | admin, cs, qa, developer — used for features and visibility, not status pickers |
| Permission overrides | Boolean allow/deny for features only |
| QA reopen | Any active Developer; history preserved |
| Ticket ID | Configurable; multi-row sequences per settings; concurrency-safe |
| Status/assignment write path | Single-transaction RPC; rollback on validation failure |
| Inactive assignee | History retained; assignment-required status needs active assignee |
| Last Admin | DB trigger blocks last active Admin deactivate/demote |
| Reporting timestamps | Latest Resolved/Closed on ticket row; cleared on exit; full history in events |
| Privileged Auth / invites | Edge Functions only; service role never in frontend |
| My Tickets (QA/Dev) | `assigned_to = auth.uid()` when not in All Tickets scope |
| All Tickets (QA/Dev) | `tickets.tab.all` permission; all tickets when granted |
| All Tickets (CS) | Permission does not bypass creator + client-map RLS |
| Comments | Four permissions; role defaults + overrides |
| Ticket edit | Single `tickets.edit`; no field-level keys |
| Admin master data | Full CRUD/deactivate via `admin.config` |

---

## 14. Example scenarios

### 14.1 Direct status change (no workflow)

Developer has access to ticket T. Current status `open`. Developer sets status to `resolved` in one step. Allowed if status active. Event logged. (Business process may discourage this in UI; **database does not forbid**.)

### 14.2 Assignee required

User sets status to `assigned_developer`. `requires_assignee = true`, `assignee_role_id = developer`. Must pick active Developer; else update rejected in RPC/constraint check.

### 14.3 CS visibility

CS-1 creates ticket for mapped client → only CS-1 sees it; CS-2 mapped to same client does not.

### 14.4 QA reopen

QA sets status `reopened`, assigns Developer D2. `ticket_status_events` and `ticket_assignment_events` recorded; `reopened_count` incremented.

### 14.5 QA All Tickets granted

QA user U has `tickets.tab.all` override `allowed=true`. U sees every ticket in All Tickets view. Developer without that permission sees only tickets where `assigned_to = U` in My Tickets.

### 14.5b CS All Tickets override does not widen rows

CS user has `tickets.tab.all` allowed but still sees only tickets they created on mapped clients (§7.1).

### 14.5c Comments

User with `comments.internal.read` and ticket access sees internal comments only; customer-facing read requires `comments.customer_facing.read`.

### 14.6 Inactive assignee blocks assignment-required status

Ticket T has `assigned_to` = Developer D (now **inactive**). User attempts status → `assigned_developer` (`requires_assignee = true`) without choosing a new assignee. RPC **fails**; no ticket or history rows updated. User retries with active Developer D2 in the same call → success; assignment and status events logged.

### 14.7 Resolved timestamp on re-entry

Ticket moves `open` → `resolved` (`resolved_at` = T1). Later `resolved` → `open` (`resolved_at` = NULL). Later `open` → `resolved` again (`resolved_at` = T2). `ticket_status_events` contains all three transitions with timestamps T1 and T2 preserved in event history.

---

## 15. Phase 3A confirmation

| Item | Status |
|------|--------|
| SQL migrations | **Not created** |
| Database objects | **Not modified** |
| Application code | **Not modified** |
| Document updated | **`docs/phase-3a-database-design.md`** |

**Phase 3A complete — awaiting explicit approval** before Phase 3B (migrations and seeds).