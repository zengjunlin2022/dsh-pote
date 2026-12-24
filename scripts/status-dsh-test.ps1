#requires -Version 5.1
<#
.SYNOPSIS
  Reports the state of the project-local DSH Desktop 0.3.0-rc.5 test environment.
.DESCRIPTION
  Read-only: shows the pinned checkout, test-owned processes, renderer endpoint,
  isolation paths and initialized Desktop profile. It never changes processes or files.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_dsh-test-env.ps1')

$config = Get-DshTestConfig
$snapshot = Get-DshTestProcessSnapshot
$state = Get-DshTestState -Config $config

Write-Host '=== DSH_TEST Desktop development environment ==='
Write-Host ('project root : ' + $config.ProjectRoot)
Write-Host ('test root    : ' + $config.Root)
Write-Host ('checkout     : ' + $config.Checkout)

$manifestPath = Join-Path $config.Checkout 'package.json'
if (Test-Path -LiteralPath $manifestPath) {
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    $head = ''
    $tag = ''
    $dirtyCount = 0
    $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $git) {
        $head = [string](& $git.Source -C $config.Checkout rev-parse --short HEAD 2>$null | Select-Object -First 1)
        $tag = [string](& $git.Source -C $config.Checkout describe --tags --exact-match 2>$null | Select-Object -First 1)
        $dirtyCount = @(& $git.Source -C $config.Checkout status --porcelain 2>$null).Count
    }
    Write-Host ('version      : ' + $manifest.version + ' (' + $tag.Trim() + ', HEAD ' + $head.Trim() + ', ' + $dirtyCount + ' local change(s))')
    if ([string]$manifest.version -ne $config.ExpectedVersion) {
        Write-Host ('WARNING      : expected version ' + $config.ExpectedVersion)
    }
}
else {
    Write-Host 'version      : checkout missing'
}

$selfChain = Get-DshTestAncestorChain -Snapshot $snapshot -ProcessId $PID
$excludeIds = @($selfChain | ForEach-Object { [int]$_.ProcessId })
$owned = Get-DshTestOwnedProcesses -Config $config -ExcludeIds $excludeIds
$ownedSnapshot = $owned.Snapshot
$electronCount = 0
foreach ($id in $owned.Ids) {
    $entry = $ownedSnapshot | Where-Object { [int]$_.ProcessId -eq [int]$id } | Select-Object -First 1
    if ($null -ne $entry -and [string]$entry.Name -eq 'electron.exe') { $electronCount += 1 }
}
$running = $electronCount -gt 0
if ($running) {
    if ($null -ne $state -and (Test-DshTestRecordedProcess -State $state -Snapshot $snapshot)) {
        Write-Host ('launcher     : pid ' + $state.pid + ' since ' + $state.startedAt)
    }
    else {
        Write-Host 'launcher     : running (launcher process detached; Electron processes are still test-owned)'
    }
}
elseif ($null -ne $state) {
    Write-Host ('launcher     : not running (stale state file for pid ' + $state.pid + ')')
}
else {
    Write-Host 'launcher     : not running'
}
Write-Host ('TEST procs   : ' + $owned.Ids.Count + ' total, ' + $electronCount + ' electron')

$targets = Get-DshTestRendererTargets -Config $config
if ($null -ne $targets) {
    $pages = @($targets | Where-Object { $_.type -eq 'page' })
    Write-Host ('renderer     : port ' + $config.RendererPort + ' open, ' + $pages.Count + ' page target(s)')
    foreach ($item in $pages) { Write-Host ('  url: ' + $item.url) }
}
else {
    Write-Host ('renderer     : port ' + $config.RendererPort + ' closed')
}
if (-not $running -and $owned.Ids.Count -gt 0) {
    Write-Host '[DSH_TEST] note: test-owned processes exist without a renderer electron process'
}

Write-Host ''
Write-Host '=== isolation paths ==='
foreach ($entry in @(
        @('DSH_HOME', $config.Home, $config.FormalHome),
        @('Electron userData', $config.UserData, $config.FormalUserData))) {
    $same = [string]::Equals([string]$entry[1], [string]$entry[2], [System.StringComparison]::OrdinalIgnoreCase)
    $stateLabel = if ($same) { 'SHARED!' } else { 'distinct' }
    $exists = Test-Path -LiteralPath $entry[1]
    Write-Host ('  ' + $entry[0])
    Write-Host ('    TEST   = ' + $entry[1] + '  (exists=' + $exists + ')')
    Write-Host ('    FORMAL = ' + $entry[2] + '  [' + $stateLabel + ']')
}
Write-Host ('  debug ports: main=' + $config.MainInspectPort + ' renderer=' + $config.RendererPort + ' host=' + $config.HostInspectPort)

Write-Host ''
Write-Host '=== test Desktop profile ==='
$profileManifest = Join-Path $config.Home 'profiles\desktop\package.json'
if (Test-Path -LiteralPath $profileManifest) {
    $profileData = Get-Content -LiteralPath $profileManifest -Raw | ConvertFrom-Json
    $dependencyNames = @()
    if ($null -ne $profileData.PSObject.Properties['dependencies'] -and $null -ne $profileData.dependencies) {
        $dependencyNames = @($profileData.dependencies.PSObject.Properties | ForEach-Object { $_.Name + '=' + $_.Value })
    }
    $bundles = @()
    if ($null -ne $profileData.PSObject.Properties['dsh'] -and $null -ne $profileData.dsh -and $null -ne $profileData.dsh.profile) {
        $bundles = @($profileData.dsh.profile.bundles)
    }
    Write-Host ('  manifest     : ' + $profileManifest)
    Write-Host ('  dependencies : ' + $(if ($dependencyNames.Count -gt 0) { $dependencyNames -join '; ' } else { '(none)' }))
    Write-Host ('  bundles      : ' + $(if ($bundles.Count -gt 0) { $bundles -join ', ' } else { '(none)' }))
}
else {
    Write-Host ('  not initialized yet: ' + $profileManifest)
    Write-Host '  (start the test Desktop once to initialize it)'
}

Write-Host ''
Write-Host '=== installed (formal) Desktop ==='
$formalProcesses = @(Get-Process -Name 'DeepSeek Harness' -ErrorAction SilentlyContinue)
Write-Host ('  processes    : ' + $formalProcesses.Count + ' (not touched by these scripts)')
exit 0
