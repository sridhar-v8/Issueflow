# Phase 3B concurrency verification inspection

The runner now tracks every launched worker and waits for those processes to exit before cleanup. Nothing has been executed against the database. The revised script is `supabase/verification/03_concurrency_runner.ps1`.

A worker is recorded in `$script:LaunchedWorkers` and in `03_concurrency_run_state.json` immediately after `Start-Process` returns. If a later launch throws, the loop stops and the processes already recorded stay in that list.

```powershell
$entry = [pscustomobject]@{
  Slot = $slot
  Process = $process
  Pid = $process.Id
  SqlFile = $destination
  Stdout = $stdout
  Stderr = $stderr
  ConfirmedExited = $false
}
$script:LaunchedWorkers += $entry
Save-RunState $Run
```

`finally` always calls `Wait-LaunchedWorkers` first. Cleanup is in the `elseif`, so it runs only when that wait finds no process still running. Each process must report `HasExited`. A non-zero worker exit still follows this path: the wave is allowed to finish, later waves are not started, and then cleanup runs.

```powershell
finally {
  $unconfirmed = @(Wait-LaunchedWorkers)
  if ($unconfirmed.Count -gt 0) {
    $script:CleanupBlockedReason = "One or more workers could not be confirmed stopped."
  }
  elseif ($script:CleanupRequired -and $script:Run) {
    $script:CleanupReport = Invoke-Cleanup
  }
}
```

The first Ctrl+C sets `Console.CancelKeyPress` with `e.Cancel = $true`. The runner launches no further workers and keeps waiting for the ones already started. After they exit, cleanup runs. A second Ctrl+C, or any wait that cannot see `HasExited`, does not start cleanup. The runner prints `RECOVERY REQUIRED` with each slot, process id, SQL file, and output path, and leaves `cleanup_blocked: true` in the state file. After those processes are gone, run `03_concurrency_runner.ps1 -CleanupOnly`. Exact-id cleanup is unchanged.

If the state file is deleted while the manifest table still exists, `03_concurrency_runner.ps1 -RecoverState` only reads the database. It lists each `run_id` and ticket id, and matches the fixture by `cs.<run-id>@concurrency.phase3b.example.com` and `CONC-<run-id>`. It writes a replacement state file only when that match is exactly one profile and one client. Several run ids require `-RunId`, and an ambiguous match writes nothing. It never deletes rows. Review the file, then run `-CleanupOnly`.

A hard kill of the runner process can still skip `finally`. The state file then blocks a new fixture until `-CleanupOnly`. Execution is still waiting for approval.

## Earlier review

Final review of the five concurrency files. Nothing has been executed.

- `supabase/verification/03_concurrency_preflight.sql`
- `supabase/verification/03_concurrency_setup.sql`
- `supabase/verification/03_concurrency_worker.sql`
- `supabase/verification/03_concurrency_cleanup.sql`
- `supabase/verification/03_concurrency_runner.ps1`

The five files are safe on the normal failure path. Cleanup does not start until every worker that was launched in the current wave has exited, and it cannot delete another run's tickets or fixture rows.

## 1. Setup fails before the manifest table exists

Setup is one transaction: the auth user, profile, client, mapping, and `public.phase3b_concurrency_ticket` commit together or roll back together. The runner marks cleanup as required only after the preflight, then calls setup. If setup fails before `COMMIT`, the database has no fixture and no manifest table. Cleanup checks `to_regclass('public.phase3b_concurrency_ticket')` and skips every ticket delete and the `DROP TABLE` when that table is absent. The fixture deletes then match the run's exact ids and delete zero rows. The verification report stays empty, so cleanup can succeed without having created anything.

## 2. Manifest inserts with privileges revoked and RLS enabled

Each worker is a `supabase db query` session connected as the table owner, the same role that created the manifest table. `set_config` only sets `request.jwt.claim.sub` so `create_ticket()` sees the test CS user. It does not `SET ROLE` to `authenticated`. `REVOKE ALL` removes rights from `PUBLIC`, `anon`, `authenticated`, and `service_role`. It does not remove the owner's rights. RLS is enabled and not forced, so the table owner bypasses it. The owner inserts the new ticket id in the same transaction as `create_ticket()`. `authenticated` still has no privilege and no policy, so an application session cannot write that table.

## 3. Workers finish before cleanup when a worker fails

Each successful `Start-Process` is stored in `$script:LaunchedWorkers` and in the run-state file before the next slot is launched. A `Start-Process` failure stops further launches and keeps the processes already stored. `finally` calls `Wait-LaunchedWorkers` before any cleanup. Cleanup runs only when every launched process has `HasExited`. A failed worker exit code still waits for the whole wave, skips later waves, and then cleans up. A hang delays cleanup. It does not let cleanup run early.

## 4. Cleanup is limited to this run

Ticket, status-event, assignment-event, field-change, and comment deletes use only ticket ids from `phase3b_concurrency_ticket` where `run_id` is this run. Manifest rows for any other `run_id` are left in place, and the table is dropped only when it is empty. The mapping is deleted only when both client id and user id match. The client requires both id and code. The profile and auth user require both id and email. Another run's generated ids, email, and client code do not match those predicates.

## 5. Interruption and stale state

The state file is written with `setup_started: true` and `cleanup_completed: false` before setup. A later start sees that pair and refuses to create a new fixture, telling you to run `03_concurrency_runner.ps1 -CleanupOnly`. That switch reuses the saved ids and does not insert anything. If the runner stops after a committed setup or committed tickets, the next `-CleanupOnly` reads the manifest and removes those exact rows. Cleanup itself is one transaction, so a cleanup that is interrupted rolls back and can be retried. A preflight collision happens before the state file marks setup as started, so `finally` does not write.

The first Ctrl+C is handled with `Console.CancelKeyPress`, `e.Cancel = $true`, and a cancellation flag. The runner stops launching more workers, keeps waiting until the ones already launched exit, and only then runs cleanup. A second Ctrl+C, or any wait that cannot observe `HasExited`, skips cleanup, prints each slot, process id, SQL file, and output path, and leaves `cleanup_blocked: true` in the state file. Recovery is to wait until those processes are gone and then run `-CleanupOnly`.

If `03_concurrency_run_state.json` is deleted while the manifest table still exists, run `03_concurrency_runner.ps1 -RecoverState`. That command is read-only. It lists each manifest `run_id`, its ticket ids, and the profile and client whose email is `cs.<run-id>@concurrency.phase3b.example.com` and whose client code is `CONC-<run-id>`. It writes a replacement state file only when that match is exactly one profile and one client. If several run ids are present, it writes nothing until you pass `-RunId`. It never deletes rows. After reviewing the file, run `-CleanupOnly`.

## Remaining risks

- A hard kill of the runner process can skip `finally`. The state file still blocks a new fixture. After the worker processes are gone, run `-CleanupOnly`.
- `auth.identities` is deleted by this run's user id alone. The auth user row still requires both that id and this run's email. The id is a new UUID checked before setup.
- Successful calls to `create_ticket()` advance the `2026` sequence. Cleanup does not move it back, so the consumed numbers remain gaps.
- The test user is inserted directly into `auth.users` with an empty password hash. It exists only until cleanup. A platform trigger that rejects that insert rolls the whole setup transaction back.

Execution is waiting for explicit approval. The runner has not been started.
