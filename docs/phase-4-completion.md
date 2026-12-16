# Phase 4 completion

Phase 4 authentication and application foundation is complete on branch `phase-4-authentication-app-foundation`. This branch is not merged into `main`.

The app signs in with Supabase Auth email and password, restores the session after refresh, loads the matching profile and role, and admits only an active Admin, CS, QA, or Developer. There is no public registration. The frontend uses the anon key only.

## Manual verification that passed

The initial Admin account is an Auth user with a confirmed email and one matching `public.profiles` row. The role is `admin` and the account status is `active`.

| Check | Result |
| --- | --- |
| Admin login with valid credentials | Redirects to `/admin` |
| Browser refresh after login | Session remains active |
| Logout | Redirects to `/login` |
| Open `/admin` after logout | Redirects to `/login` |

Signed-out checks in the local app also passed: `/`, `/admin`, `/cs`, and `/blocked` redirect to `/login`. Empty login input and an unknown account show the login errors. Show/Hide works. The login page uses the IssueFlow name, logo, and theme, including a narrow viewport.

`npm run lint` and `npm run build` passed when this phase was closed.

## Not tested with a live account

These paths are implemented and were not exercised against production. The project has one active Admin. Creating another Auth user, removing that profile, or changing the role or account status would alter production data. The last-active-Admin trigger also blocks deactivating that Admin.

| Case | Expected behavior in the app |
| --- | --- |
| Inactive account | Blocked screen, with Sign out |
| Auth user without a profile | Blocked screen, with Sign out |
| Invalid role | Blocked screen, with Sign out |
| Sign out from the blocked screen | Session cleared and `/login` shown |

An active user opening `/login` is sent to that user's role home. That redirect was reviewed in code and was not part of the final manual list above.
