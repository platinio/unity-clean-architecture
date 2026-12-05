<#
Waits for the test run start-tests.ps1 proved is on, then prints its summary and every test that did not pass.
Safe to run in the background; start-tests.ps1 is not.

  powershell -ExecutionPolicy Bypass -File wait-tests.ps1 -Project <project> [-Minutes 45]

Prints DONE with the summary, or STOPPED WITHOUT A RESULT / STILL RUNNING with the Editor's status.
Exit code 0 when a result arrived, 1 otherwise.
#>
param(
  [Parameter(Mandatory = $true)][string]$Project,
  [int]$Minutes = 45
)

$ErrorActionPreference = 'Stop'

$statusFile = Join-Path $Project 'Temp/pipeline_test_status.json'

# The CLI writes to stderr whenever the last run had a failure; Windows PowerShell would stop on that, so it is read as text.
function Invoke-Unity([string[]]$commandArguments) {
  $ErrorActionPreference = 'Continue'
  return (& unity command --no-banner --project-path $Project --format json @commandArguments 2>&1 | Out-String).Trim()
}

function Test-RunHasEnded { return (Test-Path $statusFile) -and ((Get-Content $statusFile -Raw) -match '"status"\s*:\s*"completed"') }

function Test-RunIsOn { return (Invoke-Unity @('test.status')) -match '"status"\s*:\s*"running"' }

function Write-TheResult {
  $result = Get-Content $statusFile -Raw -Encoding UTF8 | ConvertFrom-Json
  $summary = $result.summary
  Write-Output "DONE: total $($summary.total), passed $($summary.passed), failed $($summary.failed), skipped $($summary.skipped), inconclusive $($summary.inconclusive), $([math]::Round($result.duration)) s"
  foreach ($test in $result.results | Where-Object { $_.status -ne 'Passed' -and $_.status -ne 'Skipped' }) {
    $firstLine = if ($test.message) { ($test.message -split "`n")[0] } else { '' }
    Write-Output "$($test.status.ToUpper())  $($test.fullname)  $firstLine"
  }
}

$giveUpAt = (Get-Date).AddMinutes($Minutes)
$checksWithNoRunOn = 0
while ((Get-Date) -lt $giveUpAt) {
  if (Test-RunHasEnded) { Write-TheResult; exit 0 }

  # A domain reload can hide a run for a moment; three checks in a row with no run and no result is a run that died.
  $checksWithNoRunOn = if (Test-RunIsOn) { 0 } else { $checksWithNoRunOn + 1 }
  if ($checksWithNoRunOn -ge 3 -and -not (Test-RunHasEnded)) {
    Write-Output 'STOPPED WITHOUT A RESULT: the Editor no longer reports a run, and wrote no result.'
    Write-Output "Editor: $(Invoke-Unity @('editor.status'))"
    exit 1
  }
  Start-Sleep -Seconds 10
}

Write-Output "STILL RUNNING after $Minutes min: no result yet."
Write-Output "Editor: $(Invoke-Unity @('editor.status'))"
exit 1
