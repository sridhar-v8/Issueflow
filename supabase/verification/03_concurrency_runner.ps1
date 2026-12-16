# Concurrent create_ticket() verification.
# Do not run until production execution is approved.
# Each wave uses a separate database session per worker.
# Cleanup runs from finally only after every launched worker is confirmed stopped.
# -CleanupOnly retries cleanup for the saved run and does not create another fixture.
# -RecoverState reads the manifest and writes a state file. It does not delete anything.
# If more than one run is present, pass -RunId. Then run -CleanupOnly yourself.

[CmdletBinding()]
param(
  [switch]$CleanupOnly,
  [switch]$RecoverState,
  [string]$RunId
)

$ErrorActionPreference = 'Stop'
$ProjectRef = 'qhtplchdierixlmyagbp'
$VerificationDir = $PSScriptRoot
$RepoRoot = (Resolve-Path (Join-Path $VerificationDir '..\..')).Path
$StatePath = Join-Path $VerificationDir '03_concurrency_run_state.json'
$Supabase = (Get-Command supabase -ErrorAction SilentlyContinue).Source
if (-not $Supabase) {
  $Supabase = Join-Path $env:LOCALAPPDATA 'Programs\supabase\supabase.exe'
}

$script:CleanupRequired = $false
$script:Run = $null
$script:TestError = $null
$script:CleanupError = $null
$script:CleanupReport = $null
$script:LaunchedWorkers = @()
$script:CleanupBlockedReason = $null
$script:CancelFlag = New-Object System.Threading.ManualResetEventSlim $false
$script:ForceStop = New-Object System.Threading.ManualResetEventSlim $false
$script:CancelHandlerInstalled = $false
$script:CancelHandler = [System.ConsoleCancelEventHandler] {
  param($sender, $eventArgs)
  $eventArgs.Cancel = $true
  if ($script:CancelFlag.IsSet) {
    $script:ForceStop.Set()
  }
  else {
    $script:CancelFlag.Set()
  }
}
try {
  [Console]::add_CancelKeyPress($script:CancelHandler)
  $script:CancelHandlerInstalled = $true
}
catch {
  Write-Host "Ctrl+C registration was not available: $($_.Exception.Message)"
  Write-Host 'finally will still wait for launched workers before cleanup.'
}

function Write-Utf8NoBom {
  param([string]$Path, [string]$Text)
  $utf8 = New-Object System.Text.UTF8Encoding $false
  [System.IO.File]::WriteAllText($Path, $Text, $utf8)
}

function Save-RunState {
  param([hashtable]$Run)
  Write-Utf8NoBom $StatePath ($Run | ConvertTo-Json -Depth 6)
}

function Expand-Template {
  param([string]$TemplateName, [hashtable]$Tokens, [string]$Destination)
  $text = [System.IO.File]::ReadAllText((Join-Path $VerificationDir $TemplateName))
  foreach ($key in ($Tokens.Keys | Sort-Object { $_.Length } -Descending)) {
    $text = $text.Replace($key, [string]$Tokens[$key])
  }
  foreach ($key in $Tokens.Keys) {
    if ($text.Contains($key)) {
      throw "Token $key was not replaced in $TemplateName"
    }
  }
  Write-Utf8NoBom $Destination $text
}

function Invoke-SupabaseFile {
  param([string]$File, [switch]$ReadOnly)
  $arguments = @('db', 'query', '--yes', "--remote=$ProjectRef", '--file', $File)
  if ($ReadOnly) {
    $arguments = @('db', 'query', '--yes', '--read-only', "--remote=$ProjectRef", '--file', $File)
  }
  $output = & $Supabase @arguments 2>&1 | Out-String
  return @{ ExitCode = $LASTEXITCODE; Output = $output }
}

function Get-SupabaseRows {
  param([string]$Output)
  $start = $Output.IndexOf('{')
  $end = $Output.LastIndexOf('}')
  if ($start -lt 0 -or $end -le $start) {
    throw "Supabase returned no JSON result.`n$Output"
  }
  $parsed = $Output.Substring($start, $end - $start + 1) | ConvertFrom-Json
  return @($parsed.rows)
}

function Get-RunTokens {
  param([hashtable]$Run)
  return @{
    '__RUN_ID__' = $Run.run_id
    '__USER_ID__' = $Run.user_id
    '__USER_EMAIL__' = $Run.user_email
    '__CLIENT_ID__' = $Run.client_id
    '__CLIENT_CODE__' = $Run.client_code
  }
}

function Invoke-Cleanup {
  param([hashtable]$Run, [string]$WorkDir)
  $file = Join-Path $WorkDir 'cleanup.sql'
  Expand-Template '03_concurrency_cleanup.sql' (Get-RunTokens $Run) $file
  $result = Invoke-SupabaseFile $file
  if ($result.ExitCode -ne 0) {
    throw "Cleanup script failed with exit code $($result.ExitCode).`n$($result.Output)"
  }
  $rows = Get-SupabaseRows $result.Output
  if ($rows.Count -ne 1) {
    throw "Cleanup script did not return its verification row.`n$($result.Output)"
  }
  return $rows[0]
}

function Get-RemainingRecords {
  param([hashtable]$Run, [string]$WorkDir)
  $sql = @"
SELECT
  EXISTS (
    SELECT 1 FROM auth.users
    WHERE id = '$($Run.user_id)'::uuid
       OR lower(email) = lower('$($Run.user_email)')
  ) AS auth_user_remains,
  EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = '$($Run.user_id)'::uuid
       OR lower(email) = lower('$($Run.user_email)')
  ) AS profile_remains,
  EXISTS (
    SELECT 1 FROM public.clients
    WHERE id = '$($Run.client_id)'::uuid
       OR code = '$($Run.client_code)'
  ) AS client_remains,
  EXISTS (
    SELECT 1 FROM public.client_cs_users
    WHERE client_id = '$($Run.client_id)'::uuid
       OR user_id = '$($Run.user_id)'::uuid
  ) AS mapping_remains,
  to_regclass('public.phase3b_concurrency_ticket')::text AS manifest_table,
  (
    SELECT last_value
    FROM public.ticket_number_sequences
    WHERE scope_key = '2026'
  ) AS sequence_last_value;
"@
  $file = Join-Path $WorkDir 'remaining.sql'
  Write-Utf8NoBom $file $sql
  $result = Invoke-SupabaseFile $file -ReadOnly
  if ($result.ExitCode -ne 0) {
    throw "Remaining-record query failed.`n$($result.Output)"
  }
  $row = (Get-SupabaseRows $result.Output)[0]
  $ticketIds = @()
  if ($row.manifest_table) {
    $idSql = "SELECT ticket_id::text AS ticket_id, worker_slot FROM public.phase3b_concurrency_ticket WHERE run_id = '$($Run.run_id)'::uuid ORDER BY worker_slot;"
    $idFile = Join-Path $WorkDir 'remaining-ids.sql'
    Write-Utf8NoBom $idFile $idSql
    $idResult = Invoke-SupabaseFile $idFile -ReadOnly
    if ($idResult.ExitCode -ne 0) {
      throw "Manifest id query failed.`n$($idResult.Output)"
    }
    $ticketIds = @(Get-SupabaseRows $idResult.Output)
  }
  return @{ Row = $row; TicketIds = $ticketIds }
}

function Test-CleanupReport {
  param($Report)
  $failed = @()
  if ($Report.auth_user_remains) { $failed += 'auth user remains' }
  if ($Report.profile_remains) { $failed += 'profile remains' }
  if ($Report.client_remains) { $failed += 'client remains' }
  if ($Report.mapping_remains) { $failed += 'client mapping remains' }
  if ($Report.manifest_table_remains) { $failed += 'manifest table remains' }
  if ([int]$Report.manifest_rows_remaining -ne 0) { $failed += 'manifest rows remain' }
  return $failed
}

function Format-WorkerDetails {
  param($Workers)
  $lines = @()
  foreach ($worker in @($Workers)) {
    $lines += ("slot={0} pid={1} sql={2} stdout={3} stderr={4} confirmed_exited={5} exit_code={6} wait_error={7}" -f `
      $worker.Slot, $worker.Pid, $worker.SqlFile, $worker.Stdout, $worker.Stderr, $worker.ConfirmedExited, $worker.ExitCode, $worker.WaitError)
  }
  return ($lines -join [Environment]::NewLine)
}

function Update-LaunchedWorkerState {
  param($Worker)
  if (-not $script:Run) { return }
  if (-not $script:Run.launched_workers) { $script:Run.launched_workers = @() }
  $matched = $false
  foreach ($saved in @($script:Run.launched_workers)) {
    if ([int]$saved.slot -eq [int]$Worker.Slot) {
      $saved.confirmed_exited = [bool]$Worker.ConfirmedExited
      $saved.exit_code = $Worker.ExitCode
      $saved.wait_error = $Worker.WaitError
      $matched = $true
    }
  }
  if (-not $matched) {
    $script:Run.launched_workers += @{
      slot = $Worker.Slot
      pid = $Worker.Pid
      sql_file = $Worker.SqlFile
      stdout = $Worker.Stdout
      stderr = $Worker.Stderr
      confirmed_exited = [bool]$Worker.ConfirmedExited
      exit_code = $Worker.ExitCode
      wait_error = $Worker.WaitError
    }
  }
  Save-RunState $script:Run
}

function Wait-LaunchedWorkers {
  $unconfirmed = @()
  foreach ($worker in @($script:LaunchedWorkers)) {
    if ($worker.ConfirmedExited) { continue }
    if (-not $worker.Process) {
      $worker.WaitError = 'Process reference is missing.'
      $unconfirmed += $worker
      Update-LaunchedWorkerState $worker
      continue
    }
    try {
      while (-not $worker.Process.HasExited) {
        if ($script:ForceStop.IsSet) {
          $worker.WaitError = 'A second cancellation arrived before the process exited.'
          break
        }
        [void]$worker.Process.WaitForExit(500)
      }
      if ($worker.Process.HasExited) {
        $worker.ConfirmedExited = $true
        $worker.ExitCode = $worker.Process.ExitCode
        $worker.WaitError = $null
      }
      else {
        $unconfirmed += $worker
      }
    }
    catch {
      $worker.WaitError = $_.Exception.Message
      $worker.ConfirmedExited = $false
      $unconfirmed += $worker
    }
    Update-LaunchedWorkerState $worker
  }
  return @($unconfirmed)
}

function Start-WorkerWave {
  param(
    [hashtable]$Run,
    [int[]]$Slots,
    [string]$Barrier,
    [string]$SeverityId,
    [string]$WorkDir
  )
  $waveEntries = @()
  $startError = $null
  foreach ($slot in $Slots) {
    if ($script:CancelFlag.IsSet -or $script:ForceStop.IsSet) { break }
    $destination = Join-Path $WorkDir "worker-$slot.sql"
    $tokens = Get-RunTokens $Run
    $tokens['__SEVERITY_ID__'] = $SeverityId
    $tokens['__BARRIER__'] = $Barrier
    $tokens['__SLOT__'] = "$slot"
    $tokens['__SUMMARY__'] = "concurrency $($Run.run_id) slot $slot"
    Expand-Template '03_concurrency_worker.sql' $tokens $destination
    $stdout = Join-Path $WorkDir "worker-$slot.out.txt"
    $stderr = Join-Path $WorkDir "worker-$slot.err.txt"
    try {
      $process = Start-Process -FilePath $Supabase -ArgumentList @(
        'db', 'query', '--yes', "--remote=$ProjectRef", '--file', $destination
      ) -WorkingDirectory $RepoRoot -RedirectStandardOutput $stdout -RedirectStandardError $stderr -PassThru -WindowStyle Hidden
    }
    catch {
      $startError = $_
      break
    }
    $entry = [pscustomobject]@{
      Slot = $slot
      Process = $process
      Pid = $process.Id
      SqlFile = $destination
      Stdout = $stdout
      Stderr = $stderr
      ConfirmedExited = $false
      ExitCode = $null
      WaitError = $null
    }
    $script:LaunchedWorkers += $entry
    $waveEntries += $entry
    if (-not $Run.launched_workers) { $Run.launched_workers = @() }
    $Run.launched_workers += @{
      slot = $slot
      pid = $process.Id
      sql_file = $destination
      stdout = $stdout
      stderr = $stderr
      confirmed_exited = $false
      exit_code = $null
      wait_error = $null
    }
    Save-RunState $Run
  }

  $unconfirmed = @(Wait-LaunchedWorkers)
  if ($unconfirmed.Count -gt 0) {
    throw ("Launched workers could not be confirmed stopped.`n" + (Format-WorkerDetails $unconfirmed))
  }
  if ($startError) {
    throw "Start-Process failed after the workers already launched had exited. $($startError.Exception.Message)"
  }
  if ($script:CancelFlag.IsSet -or $script:ForceStop.IsSet) {
    throw 'Cancellation requested. Workers already launched were confirmed stopped. No further workers were started.'
  }
  return @($waveEntries)
}

function Invoke-RecoverState {
  param([string]$SelectedRunId, [string]$WorkDir)
  if (Test-Path $StatePath) {
    throw "State file already exists at $StatePath. It was not overwritten. Use -CleanupOnly for that saved run."
  }
  $probeFile = Join-Path $WorkDir 'recover-probe.sql'
  Write-Utf8NoBom $probeFile "SELECT to_regclass('public.phase3b_concurrency_ticket')::text AS manifest_table;"
  $probe = Invoke-SupabaseFile $probeFile -ReadOnly
  if ($probe.ExitCode -ne 0) {
    throw "Manifest probe failed.`n$($probe.Output)"
  }
  $probeRow = (Get-SupabaseRows $probe.Output)[0]
  if (-not $probeRow.manifest_table) {
    throw 'The manifest table does not exist. No run was identified and nothing was deleted.'
  }

  $file = Join-Path $WorkDir 'recover.sql'
  Write-Utf8NoBom $file @'
SELECT
  m.run_id::text AS run_id,
  m.ticket_id::text AS ticket_id,
  m.worker_slot,
  p.id::text AS user_id,
  p.email AS user_email,
  c.id::text AS client_id,
  c.code AS client_code
FROM public.phase3b_concurrency_ticket AS m
LEFT JOIN public.profiles AS p
  ON lower(p.email) = lower('cs.' || m.run_id::text || '@concurrency.phase3b.example.com')
LEFT JOIN public.clients AS c
  ON c.code = 'CONC-' || m.run_id::text
ORDER BY m.run_id, m.worker_slot;
'@
  $result = Invoke-SupabaseFile $file -ReadOnly
  if ($result.ExitCode -ne 0) {
    throw "Manifest discovery failed.`n$($result.Output)"
  }
  $rows = @(Get-SupabaseRows $result.Output)
  if ($rows.Count -eq 0 -or -not $rows[0].run_id) {
    throw 'The manifest table has no ticket rows. Fixture ids were not guessed and nothing was deleted.'
  }

  Write-Host 'Manifest discovery is read-only. No rows were deleted.'
  $groups = @($rows | Group-Object run_id)
  foreach ($group in $groups) {
    $first = @($group.Group)[0]
    $ticketList = (@($group.Group) | ForEach-Object { $_.ticket_id }) -join ', '
    Write-Host ("run {0}" -f $group.Name)
    Write-Host ("  user_id={0} email={1}" -f $first.user_id, $first.user_email)
    Write-Host ("  client_id={0} code={1}" -f $first.client_id, $first.client_code)
    Write-Host ("  ticket_ids={0}" -f $ticketList)
  }
  if ($groups.Count -gt 1 -and -not $SelectedRunId) {
    throw 'More than one run id is in the manifest. Re-run with -RecoverState -RunId <id>. Nothing was deleted.'
  }
  $selectedName = if ($SelectedRunId) { $SelectedRunId } else { [string]$groups[0].Name }
  $selected = @($groups | Where-Object { [string]$_.Name -eq $selectedName })
  if ($selected.Count -ne 1) {
    throw "Run id $selectedName was not found in the manifest. Nothing was deleted."
  }
  $sample = @($selected[0].Group)
  $userIds = @($sample | ForEach-Object { [string]$_.user_id } | Where-Object { $_ } | Select-Object -Unique)
  $emails = @($sample | ForEach-Object { [string]$_.user_email } | Where-Object { $_ } | Select-Object -Unique)
  $clientIds = @($sample | ForEach-Object { [string]$_.client_id } | Where-Object { $_ } | Select-Object -Unique)
  $codes = @($sample | ForEach-Object { [string]$_.client_code } | Where-Object { $_ } | Select-Object -Unique)
  if ($userIds.Count -ne 1 -or $emails.Count -ne 1 -or $clientIds.Count -ne 1 -or $codes.Count -ne 1) {
    throw 'This manifest run does not match exactly one fixture profile and client. State was not written and nothing was deleted.'
  }
  Save-RunState @{
    run_id = $selectedName
    user_id = $userIds[0]
    user_email = $emails[0]
    client_id = $clientIds[0]
    client_code = $codes[0]
    cleanup_completed = $false
    setup_started = $true
    recovered_from_manifest = $true
    manifest_ticket_ids = @($sample | ForEach-Object { [string]$_.ticket_id })
  }
  Write-Host "Recovered state written to $StatePath"
  Write-Host 'Review that file. Then run 03_concurrency_runner.ps1 -CleanupOnly to delete only that run.'
}

if ($CleanupOnly -and $RecoverState) {
  throw 'Use either -CleanupOnly or -RecoverState, not both.'
}
if ($RunId -and -not $RecoverState) {
  throw '-RunId is only valid with -RecoverState.'
}

$workDir = Join-Path $env:TEMP ("issueflow-concurrency-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $workDir | Out-Null

if ($RecoverState) {
  try {
    if (-not (Test-Path $Supabase)) {
      throw "Supabase CLI was not found at $Supabase"
    }
    Invoke-RecoverState -SelectedRunId $RunId -WorkDir $workDir
  }
  finally {
    if ($script:CancelHandlerInstalled) {
      [Console]::remove_CancelKeyPress($script:CancelHandler)
    }
  }
  exit 0
}

try {
  if (-not (Test-Path $Supabase)) {
    throw "Supabase CLI was not found at $Supabase"
  }

  if ($CleanupOnly) {
    if (-not (Test-Path $StatePath)) {
      throw 'No saved concurrency run exists to clean up.'
    }
    $loaded = Get-Content -Raw -Path $StatePath | ConvertFrom-Json
    $script:Run = @{
      run_id = [string]$loaded.run_id
      user_id = [string]$loaded.user_id
      user_email = [string]$loaded.user_email
      client_id = [string]$loaded.client_id
      client_code = [string]$loaded.client_code
      cleanup_completed = [bool]$loaded.cleanup_completed
      setup_started = [bool]$loaded.setup_started
    }
    $script:CleanupRequired = [bool]$script:Run.setup_started
    if (-not $script:CleanupRequired) {
      throw 'The saved run never started setup, so there is nothing to clean.'
    }
  }
  else {
    if (Test-Path $StatePath) {
      $previous = Get-Content -Raw -Path $StatePath | ConvertFrom-Json
      if ($previous.setup_started -and -not $previous.cleanup_completed) {
        throw "Run $($previous.run_id) still needs cleanup. Run 03_concurrency_runner.ps1 -CleanupOnly. No new fixture was created."
      }
    }

    $runId = [guid]::NewGuid().ToString()
    $script:Run = @{
      run_id = $runId
      user_id = [guid]::NewGuid().ToString()
      user_email = "cs.$runId@concurrency.phase3b.example.com"
      client_id = [guid]::NewGuid().ToString()
      client_code = "CONC-$runId"
      cleanup_completed = $false
      setup_started = $false
      sequence_before = $null
      severity_id = $null
      workers = @()
      launched_workers = @()
    }

    $preflightFile = Join-Path $workDir 'preflight.sql'
    Expand-Template '03_concurrency_preflight.sql' (Get-RunTokens $script:Run) $preflightFile
    $preflight = Invoke-SupabaseFile $preflightFile -ReadOnly
    if ($preflight.ExitCode -ne 0) {
      throw "Preflight failed.`n$($preflight.Output)"
    }
    $collision = (Get-SupabaseRows $preflight.Output)[0]
    $collisions = @()
    if ($collision.tokens_not_replaced) { $collisions += 'tokens were not replaced' }
    if ($collision.auth_user_collision) { $collisions += 'auth user id or email' }
    if ($collision.profile_collision) { $collisions += 'profile id or email' }
    if ($collision.client_collision) { $collisions += 'client id or code' }
    if ($collision.mapping_collision) { $collisions += 'client mapping' }
    if ($collision.manifest_table_exists) { $collisions += 'manifest table already exists' }
    if ($collisions.Count -gt 0) {
      throw ("Fixture collision. Stopped before setup: " + ($collisions -join ', '))
    }

    $clockFile = Join-Path $workDir 'clock.sql'
    Write-Utf8NoBom $clockFile @'
SELECT
  to_char(clock_timestamp() + interval '30 seconds', 'YYYY-MM-DD HH24:MI:SS.USOF') AS barrier,
  (
    SELECT last_value
    FROM public.ticket_number_sequences
    WHERE scope_key = '2026'
  ) AS sequence_before;
'@
    $clock = Invoke-SupabaseFile $clockFile -ReadOnly
    if ($clock.ExitCode -ne 0) {
      throw "Could not read the database clock.`n$($clock.Output)"
    }
    $clockRow = (Get-SupabaseRows $clock.Output)[0]
    $script:Run.sequence_before = $clockRow.sequence_before
    $script:Run.setup_started = $true
    $script:CleanupRequired = $true
    Save-RunState $script:Run

    $setupFile = Join-Path $workDir 'setup.sql'
    Expand-Template '03_concurrency_setup.sql' (Get-RunTokens $script:Run) $setupFile
    $setup = Invoke-SupabaseFile $setupFile
    if ($setup.ExitCode -ne 0) {
      throw "Setup failed and its transaction was rolled back by the database.`n$($setup.Output)"
    }
    $setupRow = (Get-SupabaseRows $setup.Output)[0]
    if (-not $setupRow.severity_id) {
      throw 'Active high severity was not found.'
    }
    $script:Run.severity_id = [string]$setupRow.severity_id
    Save-RunState $script:Run

    $waves = @(@(1, 2), @(3, 4, 5, 6))
    foreach ($wave in $waves) {
      if ($script:CancelFlag.IsSet -or $script:ForceStop.IsSet) {
        throw 'Cancellation requested. No further worker wave was launched.'
      }
      $barrierFile = Join-Path $workDir ("barrier-" + ($wave -join '-') + '.sql')
      Write-Utf8NoBom $barrierFile "SELECT to_char(clock_timestamp() + interval '30 seconds', 'YYYY-MM-DD HH24:MI:SS.USOF') AS barrier;"
      $barrierResult = Invoke-SupabaseFile $barrierFile -ReadOnly
      if ($barrierResult.ExitCode -ne 0) {
        throw "Could not calculate the worker barrier.`n$($barrierResult.Output)"
      }
      $barrier = [string](Get-SupabaseRows $barrierResult.Output)[0].barrier
      $workers = Start-WorkerWave -Run $script:Run -Slots $wave -Barrier $barrier -SeverityId $script:Run.severity_id -WorkDir $workDir
      foreach ($worker in $workers) {
        $stdout = if (Test-Path $worker.Stdout) { Get-Content -Raw -Path $worker.Stdout } else { '' }
        $stderr = if (Test-Path $worker.Stderr) { Get-Content -Raw -Path $worker.Stderr } else { '' }
        $parsed = $null
        $parseError = $null
        try {
          $parsed = Get-SupabaseRows ($stdout + $stderr)
        }
        catch {
          $parseError = $_.Exception.Message
        }
        $script:Run.workers += @{
          slot = $worker.Slot
          exit_code = $worker.Process.ExitCode
          ticket_id = if ($parsed) { [string]$parsed[0].ticket_id } else { $null }
          ticket_number = if ($parsed) { [string]$parsed[0].ticket_number } else { $null }
          backend_pid = if ($parsed) { $parsed[0].backend_pid } else { $null }
          call_started = if ($parsed) { [string]$parsed[0].call_started } else { $null }
          call_finished = if ($parsed) { [string]$parsed[0].call_finished } else { $null }
          parse_error = $parseError
          output = $stdout
          error = $stderr
        }
      }
      Save-RunState $script:Run
      $failedSlots = @($script:Run.workers | Where-Object { $_.slot -in $wave -and ($_.exit_code -ne 0 -or -not $_.ticket_id) })
      if ($failedSlots.Count -gt 0) {
        throw ("Worker slots failed: " + (($failedSlots | ForEach-Object { $_.slot }) -join ', '))
      }
    }

    $manifestFile = Join-Path $workDir 'manifest.sql'
    Write-Utf8NoBom $manifestFile @"
SELECT
  m.worker_slot,
  m.ticket_id::text AS ticket_id,
  t.ticket_number,
  t.created_by::text AS created_by
FROM public.phase3b_concurrency_ticket AS m
JOIN public.tickets AS t ON t.id = m.ticket_id
WHERE m.run_id = '$($script:Run.run_id)'::uuid
ORDER BY m.worker_slot;
"@
    $manifest = Invoke-SupabaseFile $manifestFile -ReadOnly
    if ($manifest.ExitCode -ne 0) {
      throw "Could not read the ticket manifest.`n$($manifest.Output)"
    }
    $script:Run.manifest = @(Get-SupabaseRows $manifest.Output)
    Save-RunState $script:Run

    $numbers = @($script:Run.manifest | ForEach-Object { [string]$_.ticket_number })
    $ids = @($script:Run.manifest | ForEach-Object { [string]$_.ticket_id })
    if ($ids.Count -ne 6 -or (@($ids | Select-Object -Unique).Count) -ne 6) {
      throw "Expected 6 distinct ticket ids and found $($ids.Count)."
    }
    $invalid = @($numbers | Where-Object { $_ -notmatch '^IF-[0-9]{4}-[0-9]{6}$' })
    if ($invalid.Count -gt 0) {
      throw ("Ticket numbers outside IF-YYYY-000000: " + ($invalid -join ', '))
    }
    if ((@($numbers | Select-Object -Unique).Count) -ne $numbers.Count) {
      throw ("Duplicate ticket numbers: " + ($numbers -join ', '))
    }
    $sequenceValues = @($numbers | ForEach-Object { [int]($_ -replace '^IF-[0-9]{4}-', '') } | Sort-Object)
    $sequenceStart = [int]$script:Run.sequence_before
    $expected = @(($sequenceStart + 1)..($sequenceStart + 6))
    $missing = @($expected | Where-Object { $_ -notin $sequenceValues })
    if ($missing.Count -gt 0 -or $sequenceValues.Count -ne 6) {
      throw ("Sequence values $sequenceValues do not match expected allocations $expected.")
    }
  }
}
catch {
  $script:TestError = $_
}
finally {
  $unconfirmed = @()
  try {
    $unconfirmed = @(Wait-LaunchedWorkers)
  }
  catch {
    $unconfirmed = @($script:LaunchedWorkers | Where-Object { -not $_.ConfirmedExited })
    if ($unconfirmed.Count -gt 0) {
      $script:CleanupBlockedReason = "Could not confirm worker exit. $($_.Exception.Message)"
    }
  }
  if ($unconfirmed.Count -gt 0) {
    $script:CleanupBlockedReason = "One or more workers could not be confirmed stopped.`n" + (Format-WorkerDetails $unconfirmed)
    if ($script:Run) {
      $script:Run.cleanup_completed = $false
      $script:Run.cleanup_blocked = $true
      $script:Run.cleanup_blocked_reason = $script:CleanupBlockedReason
      Save-RunState $script:Run
    }
  }
  elseif ($script:CleanupRequired -and $script:Run) {
    try {
      $script:CleanupReport = Invoke-Cleanup -Run $script:Run -WorkDir $workDir
      $failures = @(Test-CleanupReport $script:CleanupReport)
      if ($failures.Count -gt 0) {
        $remaining = Get-RemainingRecords -Run $script:Run -WorkDir $workDir
        throw ("Cleanup finished without removing every test record: " + ($failures -join ', ') + ". Remaining query: " + ($remaining.Row | ConvertTo-Json -Compress) + ". Manifest ids: " + ($remaining.TicketIds | ConvertTo-Json -Compress))
      }
      $script:Run.cleanup_completed = $true
      $script:Run.cleanup_error = $null
      $script:Run.sequence_after_cleanup = $script:CleanupReport.sequence_last_value
      Save-RunState $script:Run
    }
    catch {
      $script:CleanupError = $_
      $script:Run.cleanup_completed = $false
      $script:Run.cleanup_error = $_.Exception.Message
      Save-RunState $script:Run
      try {
        $remaining = Get-RemainingRecords -Run $script:Run -WorkDir $workDir
        $script:Run.remaining = @{
          row = $remaining.Row
          ticket_ids = $remaining.TicketIds
        }
        Save-RunState $script:Run
      }
      catch {
        $script:Run.remaining_query_error = $_.Exception.Message
        Save-RunState $script:Run
      }
    }
  }
  if ($script:CancelHandlerInstalled) {
    [Console]::remove_CancelKeyPress($script:CancelHandler)
  }
}

Write-Host "Run directory: $workDir"
if ($script:Run) {
  Write-Host ("Run id: " + $script:Run.run_id)
  if ($script:Run.manifest) {
    Write-Host 'Manifest:'
    $script:Run.manifest | ForEach-Object {
      Write-Host ("slot {0} ticket {1} number {2}" -f $_.worker_slot, $_.ticket_id, $_.ticket_number)
    }
  }
}
if ($script:CleanupBlockedReason) {
  Write-Host 'RECOVERY REQUIRED. Cleanup was not started.'
  Write-Host $script:CleanupBlockedReason
  Write-Host "Run state remains at $StatePath"
  Write-Host 'Wait until those worker processes have exited, then run 03_concurrency_runner.ps1 -CleanupOnly.'
  exit 3
}
if ($script:CleanupError) {
  Write-Host 'CLEANUP FAILED. Cleanup did not succeed.'
  Write-Host $script:CleanupError.Exception.Message
  if ($script:Run.remaining) {
    Write-Host 'Remaining test records:'
    Write-Host ($script:Run.remaining | ConvertTo-Json -Depth 6)
  }
  if ($script:Run.remaining_query_error) {
    Write-Host 'Remaining-record query also failed:'
    Write-Host $script:Run.remaining_query_error
  }
  exit 2
}
if ($script:CleanupRequired) {
  Write-Host 'CLEANUP SUCCEEDED. No fixture rows or manifest ticket ids remain. The sequence counter was not modified by cleanup.'
  if ($script:CleanupReport) {
    Write-Host ("Sequence last_value after cleanup: " + $script:CleanupReport.sequence_last_value)
  }
}
if ($script:TestError) {
  Write-Host 'TEST FAILED.'
  Write-Host $script:TestError.Exception.Message
  exit 1
}
if (-not $CleanupOnly) {
  Write-Host 'TEST PASSED.'
}
exit 0
