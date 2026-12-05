<#
Tests for hooks/guard-test-starts.ps1. No test framework needed:

  powershell -ExecutionPolicy Bypass -File tests/guard-test-starts.tests.ps1

Each case is a call a session could make and whether the guard must let it through. Exit code 0 when every case
holds, 1 otherwise.
#>

. (Join-Path $PSScriptRoot '..\hooks\guard-test-starts.ps1')

$failures = 0

function Assert-Call([string]$expected, [string]$toolName, [string]$command, [bool]$inTheBackground, [string]$why) {
  $payload = [pscustomobject]@{ tool_name = $toolName; tool_input = [pscustomobject]@{ command = $command; run_in_background = $inTheBackground } }
  $actual = if (Get-TestStartBlockReason $payload) { 'block' } else { 'allow' }
  if ($actual -ne $expected) {
    $script:failures++
    Write-Output "FAIL  expected $expected, got $actual  [$why]`n      $toolName  $command"
  }
}

$start = 'powershell -ExecutionPolicy Bypass -File "C:/p/skills/feature/scripts/start-tests.ps1" -Project "C:/Game" -Mode editor'
$wait = 'powershell -ExecutionPolicy Bypass -File "C:/p/skills/feature/scripts/wait-tests.ps1" -Project "C:/Game"'

# ---- launches by hand -----------------------------------------------------------------------------
Assert-Call 'block' 'Bash' 'unity command --no-banner --project-path . --format json test.run --mode editor --async-tests true' $false 'a launch by hand'
Assert-Call 'block' 'Bash' 'unity command --project-path . test.run --mode playmode --async_tests true | head -c 400' $false 'a launch cut short with head'
Assert-Call 'block' 'Bash' 'bash runtests.sh editor; unity command test.run --mode editor' $true 'a launch in a background job'
Assert-Call 'block' 'PowerShell' 'unity command --project-path . test.run --mode editor --async-tests true' $false 'a launch from PowerShell'
Assert-Call 'block' 'Bash' 'unity command --project-path . test_run --mode editor' $false 'the underscore spelling'

# ---- the start script -----------------------------------------------------------------------------
Assert-Call 'allow' 'Bash' $start $false 'the start script in the foreground'
Assert-Call 'allow' 'PowerShell' $start $false 'the start script from PowerShell'
Assert-Call 'block' 'Bash' $start $true 'the start script in the background'
Assert-Call 'allow' 'Bash' "$start && $wait" $false 'start, then wait, in one foreground call'

# ---- everything else ------------------------------------------------------------------------------
Assert-Call 'allow' 'Bash' $wait $true 'the wait may run in the background'
Assert-Call 'allow' 'Bash' 'unity command --project-path . --format json test.status' $false 'asking whether a run is on'
Assert-Call 'allow' 'Bash' 'unity command --project-path . --format json editor.status' $false 'asking for the Editor'
Assert-Call 'allow' 'Bash' 'dotnet test Tests~/TurnBased.Tests.csproj' $true 'tests outside Unity'
Assert-Call 'allow' 'Bash' 'grep -rn "test.runner" Packages/manifest.json' $false 'a word that only looks like the launch'
Assert-Call 'allow' 'Read' 'unity command test.run' $false 'not a shell call'

if ($failures -gt 0) { Write-Output "$failures case(s) failed"; exit 1 }
Write-Output 'All cases hold.'
exit 0
