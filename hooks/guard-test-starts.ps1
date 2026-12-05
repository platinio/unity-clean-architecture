<#
PreToolUse hook -- a Unity test run is started only through start-tests.ps1, and in the foreground.

Why: the Editor writes the test result only when a run ends, so a launch that failed looks exactly like a run that
is still going. Sessions launched runs by hand or in a background job, said "the tests are running", and waited on
nothing until the owner noticed. start-tests.ps1 does not answer until the Editor itself says the run is on.

Applies to every caller. Blocks with exit code 2; stderr is fed back as the reason, and names the command to run
instead. Registered in hooks/hooks.json for PreToolUse on Bash and PowerShell.
#>

$ErrorActionPreference = 'Stop'

$StartScript = (Join-Path $PSScriptRoot '..\skills\feature\scripts\start-tests.ps1') -replace '\\', '/'
$WaitScript = (Join-Path $PSScriptRoot '..\skills\feature\scripts\wait-tests.ps1') -replace '\\', '/'

function Get-TestStartBlockReason($payload) {
  if ([string]$payload.tool_name -notin @('Bash', 'PowerShell')) { return $null }

  $command = [string]$payload.tool_input.command
  $isRunInTheBackground = $payload.tool_input.run_in_background -eq $true
  if (Test-CallsTheStartScript $command) {
    if ($isRunInTheBackground) { return Get-BackgroundStartReason }
    return $null
  }

  if (Test-LaunchesATestRun $command) { return Get-HandLaunchReason }
  return $null
}

function Test-CallsTheStartScript([string]$command) { return $command -match 'start-tests\.ps1' }

function Test-LaunchesATestRun([string]$command) { return $command -match '\btest[._]run\b' }

function Get-HandLaunchReason {
  return @"
BLOCKED: a Unity test run is started only through start-tests.ps1, which proves the run is on before it answers.
A launch by hand can fail silently, and the result file looks the same for a failed launch and a run in progress.

Start it in the foreground, and say the tests are running only after it prints RUNNING:
  powershell -ExecutionPolicy Bypass -File "$StartScript" -Project "<project>" -Mode editor
  powershell -ExecutionPolicy Bypass -File "$StartScript" -Project "<project>" -Mode playmode -Filter <text> -FilterType testName

Then wait for the result (this one may run in the background):
  powershell -ExecutionPolicy Bypass -File "$WaitScript" -Project "<project>"
"@
}

function Get-BackgroundStartReason {
  return @"
BLOCKED: start-tests.ps1 runs in the foreground, so its RUNNING or NOT STARTED reaches you before you report anything.
Run it again without run_in_background. Only the wait goes to the background:
  powershell -ExecutionPolicy Bypass -File "$WaitScript" -Project "<project>"
"@
}

$isRunAsAHook = $MyInvocation.InvocationName -ne '.'
if ($isRunAsAHook) {
  # Never block on our own bug: an unreadable payload or a failure in here lets the call through.
  try   { $payload = [Console]::In.ReadToEnd() | ConvertFrom-Json } catch { exit 0 }
  try   { $reason = Get-TestStartBlockReason $payload }              catch { exit 0 }

  if ($reason) {
    [Console]::Error.WriteLine($reason)
    exit 2
  }
  exit 0
}
