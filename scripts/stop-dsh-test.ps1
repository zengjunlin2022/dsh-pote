#requires -Version 5.1
<#
.SYNOPSIS
  Stops only the DSH Desktop development instance owned by this project's DSH_TEST.
.DESCRIPTION
  A process is test-owned only when its executable path or command line points inside
  <project>\DSH_TEST. This shell and its ancestors are excluded, every forced stop
  rechecks the PID creation time, and the installed DeepSeek Harness application is
  never targeted. The state file is left in place and status treats a dead PID as stale.
#>
[CmdletBinding()]
param(
    [int]$GraceSeconds = 8
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_dsh-test-env.ps1')

$config = Get-DshTestConfig
Write-Host ("[DSH_TEST] stop: " + $config.Root)

$snapshot = Get-DshTestProcessSnapshot
$selfChain = Get-DshTestAncestorChain -Snapshot $snapshot -ProcessId $PID
$excludeIds = @($selfChain | ForEach-Object { [int]$_.ProcessId })
$owned = Get-DshTestOwnedProcesses -Config $config -ExcludeIds $excludeIds
$snapshot = $owned.Snapshot
$ownedIds = @($owned.Ids)

if ($ownedIds.Count -eq 0) {
    Write-Host '[DSH_TEST] nothing to stop: no test-owned process is running'
    Write-Host '[DSH_TEST] stop complete'
    exit 0
}

$depths = @{}
foreach ($id in $ownedIds) {
    $depths[[int]$id] = [math]::Max((Get-DshTestProcessDepth -Snapshot $snapshot -ProcessId ([int]$id)), 1)
}

# Ask the visible Electron windows to close first; if Windows only hides the window
# (tray behavior), the bounded wait below falls back to stopping test-owned processes.
$windowsClosed = 0
foreach ($id in $ownedIds) {
    $entry = $snapshot | Where-Object { [int]$_.ProcessId -eq [int]$id } | Select-Object -First 1
    if ($null -eq $entry -or [string]$entry.Name -ne 'electron.exe') { continue }
    try {
        $live = Get-Process -Id ([int]$id) -ErrorAction Stop
        if ($live.MainWindowHandle -ne 0 -and $live.CloseMainWindow()) { $windowsClosed += 1 }
    }
    catch {
        # The process may already have exited between the snapshot and this call.
    }
}
Write-Host ('[DSH_TEST] asked ' + $windowsClosed + ' desktop window(s) to close, waiting up to ' + $GraceSeconds + 's ...')

$deadline = (Get-Date).AddSeconds($GraceSeconds)
$allGone = $false
while ((Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 500
    $remaining = @()
    foreach ($id in $ownedIds) {
        $live = Get-CimInstance -ClassName Win32_Process -Filter ('ProcessId = ' + [int]$id) -ErrorAction SilentlyContinue
        if ($null -ne $live) { $remaining += [int]$id }
    }
    if ($remaining.Count -eq 0) {
        $allGone = $true
        break
    }
}

if ($allGone) {
    Write-Host '[DSH_TEST] the test Desktop exited cleanly'
}
else {
    Write-Host '[DSH_TEST] forcing the remaining test-owned processes to stop (children first)'
    $order = @($ownedIds) | Sort-Object -Property @{ Expression = { $depths[[int]$_] } } -Descending
    foreach ($id in $order) {
        $entry = $snapshot | Where-Object { [int]$_.ProcessId -eq [int]$id } | Select-Object -First 1
        if ($null -eq $entry) { continue }
        $created = [datetime]$entry.CreationDate
        if ($created.Kind -eq [System.DateTimeKind]::Unspecified) {
            $created = [datetime]::SpecifyKind($created, [System.DateTimeKind]::Local)
        }
        [void](Stop-DshTestVerifiedProcess -ProcessId ([int]$id) -CreationDateUtc $created.ToUniversalTime())
    }
}

Start-Sleep -Milliseconds 800
$after = Get-DshTestProcessSnapshot
$afterOwned = @()
foreach ($item in $after) {
    if ($excludeIds -contains [int]$item.ProcessId) { continue }
    if (Test-DshTestOwnedProcess -Process $item -Root $config.Root) { $afterOwned += $item }
}
if ($afterOwned.Count -gt 0) {
    Write-Host ('[DSH_TEST] WARNING: ' + $afterOwned.Count + ' test-owned process(es) still alive:')
    foreach ($item in $afterOwned) {
        Write-Host ('  pid ' + $item.ProcessId + ' ' + $item.Name + ' :: ' + $item.CommandLine)
    }
    Write-Host '[DSH_TEST] stop incomplete'
    exit 1
}

Write-Host '[DSH_TEST] no test-owned process remains'
Write-Host '[DSH_TEST] stop complete'
exit 0
