<#
Starts a Unity test run in the open Editor and proves it started. Run it in the foreground: its answer is what
says whether a run is going. Waiting for the result is wait-tests.ps1's job, which may run in the background.

  powershell -ExecutionPolicy Bypass -File start-tests.ps1 -Project <project> -Mode editor|playmode [-Filter <text>] [-FilterType testName|assembly|category]

Prints one line that starts with RUNNING, FINISHED or NOT STARTED, and the evidence under it.
Exit code 0 when the run is going or already done, 1 when it did not start.

Why it exists: the Editor writes Temp/pipeline_test_status.json only when a run ends, so a run that never started
looks exactly like one that is still going. A launch is not trusted until the Editor itself says the run is on.
#>
param(
  [Parameter(Mandatory = $true)][string]$Project,
  [Parameter(Mandatory = $true)][ValidateSet('editor', 'playmode')][string]$Mode,
  [string]$Filter = '',
  [ValidateSet('testName', 'assembly', 'category')][string]$FilterType = 'testName',
  [int]$SecondsToBeReady = 120,
  [int]$SecondsToStart = 60
)

$ErrorActionPreference = 'Stop'

$statusFile = Join-Path $Project 'Temp/pipeline_test_status.json'
$requestFile = Join-Path $Project 'Temp/pipeline_test_request.json'

# The CLI writes to stderr whenever the last run had a failure; Windows PowerShell would stop on that, so it is read as text.
function Invoke-Unity([string[]]$commandArguments) {
  $ErrorActionPreference = 'Continue'
  $output = & unity command --no-banner --project-path $Project --format json @commandArguments 2>&1 | Out-String
  return [pscustomobject]@{ Output = $output.Trim(); ExitCode = $LASTEXITCODE }
}

function Get-EditorStatus { return (Invoke-Unity @('editor.status')).Output }

function Test-EditorIsReady([string]$editorStatus) {
  return $editorStatus -match '"status"\s*:\s*"ready"' -and $editorStatus -match '"compiling"\s*:\s*false' -and $editorStatus -match '"domainReloadInProgress"\s*:\s*false'
}

function Test-RunIsOn { return (Invoke-Unity @('test.status')).Output -match '"status"\s*:\s*"running"' }

function Test-RunHasEnded { return (Test-Path $statusFile) -and ((Get-Content $statusFile -Raw) -match '"status"\s*:\s*"completed"') }

function Write-NotStarted([string]$why, [string]$evidence) {
  Write-Output "NOT STARTED: $why"
  Write-Output $evidence
  Write-Output "Editor: $(Get-EditorStatus)"
  exit 1
}

function Wait-ForTheEditor {
  $giveUpAt = (Get-Date).AddSeconds($SecondsToBeReady)
  while ((Get-Date) -lt $giveUpAt) {
    $editorStatus = Get-EditorStatus
    if (Test-EditorIsReady $editorStatus) { return }
    Start-Sleep -Seconds 2
  }
  Write-NotStarted "the Editor was not ready within $SecondsToBeReady s" ''
}

function Wait-ForTheRunToBeOn([string]$launchOutput) {
  $giveUpAt = (Get-Date).AddSeconds($SecondsToStart)
  while ((Get-Date) -lt $giveUpAt) {
    if (Test-RunHasEnded) { return 'FINISHED' }
    if (Test-RunIsOn) { return 'RUNNING' }
    Start-Sleep -Seconds 2
  }
  Write-NotStarted "the Editor did not report the run as on within $SecondsToStart s" "Launch answered: $launchOutput"
}

if (Test-RunIsOn) {
  Write-NotStarted 'another run is still on; wait for it (wait-tests.ps1) before starting one' "Request: $(Get-Content $requestFile -Raw -ErrorAction SilentlyContinue)"
}

Wait-ForTheEditor
Remove-Item $statusFile -ErrorAction SilentlyContinue

$launchArguments = @('test.run', '--mode', $Mode, '--async-tests', 'true')
if ($Filter) { $launchArguments += @('--filter', $Filter, '--filter-type', $FilterType) }
$launch = Invoke-Unity $launchArguments
if ($launch.ExitCode -ne 0 -or $launch.Output -match '"error"|refused|unknown option|not recognized') {
  Write-NotStarted "the launch was refused (exit $($launch.ExitCode))" "Launch answered: $($launch.Output)"
}

$state = Wait-ForTheRunToBeOn $launch.Output
$what = if ($Filter) { "$Mode, $FilterType '$Filter'" } else { "$Mode, every test" }
Write-Output "${state}: $what"
Write-Output "Request: $(Get-Content $requestFile -Raw -ErrorAction SilentlyContinue)"
exit 0
