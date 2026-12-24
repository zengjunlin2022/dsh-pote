#requires -Version 5.1
<#
.SYNOPSIS
  Verifies the project-local DSH Desktop 0.3.0-rc.5 development test environment.
.DESCRIPTION
  Read-only checks for the pinned official checkout and artifacts, per-project
  DSH_HOME / Electron userData, running test-owned Desktop, loopback renderer
  endpoint, initialized profile and git ignore coverage. Exit 0 only when every
  required check passes. Start the test Desktop first.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_dsh-test-env.ps1')

$config = Get-DshTestConfig
$failures = New-Object System.Collections.ArrayList
$passed = 0
function Add-Result {
    param([string]$Name, [bool]$Ok, [string]$Detail)
    if ($Ok) {
        Write-Host ('PASS  ' + $Name + '  ' + $Detail)
        $script:passed = $script:passed + 1
    }
    else {
        Write-Host ('FAIL  ' + $Name + '  ' + $Detail)
        [void]$script:failures.Add($Name + ' :: ' + $Detail)
    }
}

Write-Host '=== DSH_TEST Desktop isolation verification ==='
Write-Host ('root: ' + $config.Root)
Write-Host ''

$rootItem = Get-Item -LiteralPath $config.Root -Force -ErrorAction SilentlyContinue
Add-Result 'DSH_TEST is a real directory inside the project' (
    $null -ne $rootItem -and
    ($rootItem.Attributes -band [System.IO.FileAttributes]::Directory) -ne 0 -and
    ($rootItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0 -and
    $rootItem.FullName.StartsWith(($config.ProjectRoot.TrimEnd('\') + '\'), [System.StringComparison]::OrdinalIgnoreCase)
) $config.Root

# 1. Pinned source and build artifacts.
$manifestPath = Join-Path $config.Checkout 'package.json'
if (Test-Path -LiteralPath $manifestPath) {
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    Add-Result 'checkout version is 0.3.0-rc.5' ([string]$manifest.version -eq '0.3.0-rc.5') ([string]$manifest.name + '@' + [string]$manifest.version)
}
else {
    Add-Result 'checkout version is 0.3.0-rc.5' $false ('missing ' + $manifestPath)
}

$git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($null -ne $git) {
    $head = ([string](& $git.Source -C $config.Checkout rev-parse HEAD 2>$null | Select-Object -First 1)).Trim()
    $tag = ([string](& $git.Source -C $config.Checkout describe --tags --exact-match 2>$null | Select-Object -First 1)).Trim()
    Add-Result 'checkout is pinned to official rc.5 commit' ($head -eq $config.ExpectedCommit -and $tag -eq $config.ExpectedTag) ($tag + ' ' + $head)
    $dirtyCount = @(& $git.Source -C $config.Checkout status --porcelain 2>$null).Count
    if ($dirtyCount -gt 0) { Write-Host ('INFO  checkout has ' + $dirtyCount + ' local change(s) included in the built artifacts') }
}
else {
    Add-Result 'checkout is pinned to official rc.5 commit' $false 'git not found on PATH'
}

$missingArtifacts = @()
foreach ($artifact in (Get-DshTestRequiredArtifacts -Config $config)) {
    if (-not (Test-Path -LiteralPath $artifact)) { $missingArtifacts += $artifact }
}
Add-Result 'Desktop/CLI build artifacts exist' ($missingArtifacts.Count -eq 0) $(if ($missingArtifacts.Count -eq 0) { 'desktop main, desktop-host, cli bin' } else { 'missing: ' + ($missingArtifacts -join ', ') })

if (Test-Path -LiteralPath $config.PnpmEntry) {
    $pnpmVersion = ([string](& $config.Node $config.PnpmEntry --version 2>$null | Select-Object -First 1)).Trim()
    Add-Result 'project-local pnpm is 11.28.5' ($pnpmVersion -eq $config.PnpmVersion) ($config.PnpmEntry + ' -> ' + $pnpmVersion)
}
else {
    Add-Result 'project-local pnpm is 11.28.5' $false ('missing ' + $config.PnpmEntry)
}

# 2. Isolation paths are under DSH_TEST, distinct from installed/global state and real directories.
$rootPrefix = $config.Root.TrimEnd('\') + '\'
foreach ($entry in @(
        @('DSH_HOME', $config.Home, $config.FormalHome),
        @('Electron userData', $config.UserData, $config.FormalUserData))) {
    $realPath = [System.IO.Path]::GetFullPath([string]$entry[1])
    $underTestRoot = $realPath.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)
    $differentFromFormal = -not [string]::Equals($realPath, [System.IO.Path]::GetFullPath([string]$entry[2]), [System.StringComparison]::OrdinalIgnoreCase)
    $item = $null
    if (Test-Path -LiteralPath $realPath) { $item = Get-Item -LiteralPath $realPath -Force -ErrorAction SilentlyContinue }
    $isRealDirectory = $null -ne $item -and ($item.Attributes -band [System.IO.FileAttributes]::Directory) -ne 0 -and ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0
    Add-Result ($entry[0] + ' is isolated under DSH_TEST') ($underTestRoot -and $differentFromFormal -and $isRealDirectory) ($realPath + ' ; formal=' + $entry[2])
}
Add-Result 'debug ports are distinct' (
    $config.MainInspectPort -ne $config.RendererPort -and
    $config.MainInspectPort -ne $config.HostInspectPort -and
    $config.RendererPort -ne $config.HostInspectPort
) ('main=' + $config.MainInspectPort + ' renderer=' + $config.RendererPort + ' host=' + $config.HostInspectPort)

# 3. The test Desktop is running and owned by DSH_TEST.
$snapshot = Get-DshTestProcessSnapshot
$selfChain = Get-DshTestAncestorChain -Snapshot $snapshot -ProcessId $PID
$excludeIds = @($selfChain | ForEach-Object { [int]$_.ProcessId })
$owned = Get-DshTestOwnedProcesses -Config $config -ExcludeIds $excludeIds
$testElectron = @()
foreach ($id in $owned.Ids) {
    $entry = $owned.Snapshot | Where-Object { [int]$_.ProcessId -eq [int]$id } | Select-Object -First 1
    if ($null -ne $entry -and [string]$entry.Name -eq 'electron.exe') { $testElectron += $entry }
}
Add-Result 'test Desktop Electron process is running' ($testElectron.Count -gt 0) ($testElectron.Count.ToString() + ' electron process(es), ' + $owned.Ids.Count + ' test-owned total')
if ($testElectron.Count -gt 0) {
    $allExeInside = $true
    foreach ($entry in $testElectron) {
        $exe = [string]$entry.ExecutablePath
        if ($exe -eq '' -or -not $exe.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) { $allExeInside = $false }
    }
    Add-Result 'Electron executables live inside DSH_TEST' $allExeInside ([string]$testElectron[0].ExecutablePath)
}
else {
    Add-Result 'Electron executables live inside DSH_TEST' $false 'no test Desktop Electron process'
}

$state = Get-DshTestState -Config $config
$stateMatches = $false
if ($null -ne $state) {
    $homeProperty = $state.PSObject.Properties['dshHome']
    $userDataProperty = $state.PSObject.Properties['userData']
    if ($null -ne $homeProperty -and $null -ne $userDataProperty) {
        $stateMatches =
            [string]::Equals([System.IO.Path]::GetFullPath([string]$homeProperty.Value), [System.IO.Path]::GetFullPath($config.Home), [System.StringComparison]::OrdinalIgnoreCase) -and
            [string]::Equals([System.IO.Path]::GetFullPath([string]$userDataProperty.Value), [System.IO.Path]::GetFullPath($config.UserData), [System.StringComparison]::OrdinalIgnoreCase)
    }
}
Add-Result 'recorded launch state points at isolated paths' $stateMatches ([string]$config.StateFile)

# 4. Renderer endpoint is loopback-only and owned by the test Desktop.
$connections = @()
try {
    $connections = @(Get-NetTCPConnection -LocalPort $config.RendererPort -State Listen -ErrorAction Stop)
}
catch {
    $connections = @()
}
if ($connections.Count -gt 0) {
    $allLoopback = $true
    $ownerIds = @()
    foreach ($connection in $connections) {
        $address = $null
        try { $address = [System.Net.IPAddress]::Parse([string]$connection.LocalAddress) } catch { $address = $null }
        if ($null -eq $address -or -not [System.Net.IPAddress]::IsLoopback($address)) { $allLoopback = $false }
        $ownerIds += [int]$connection.OwningProcess
    }
    $uniqueOwners = @($ownerIds | Sort-Object -Unique)
    $allOwned = $uniqueOwners.Count -gt 0
    foreach ($ownerId in $uniqueOwners) {
        if ($owned.Ids -notcontains [int]$ownerId) { $allOwned = $false }
    }
    $addressList = (@($connections | ForEach-Object { [string]$_.LocalAddress + ':' + $_.LocalPort }) | Sort-Object -Unique) -join ', '
    Add-Result 'renderer debug endpoint listens only on loopback' $allLoopback $addressList
    Add-Result 'renderer debug port is owned by test processes' $allOwned ('pid(s) ' + ($uniqueOwners -join ', '))
}
else {
    Add-Result 'renderer debug endpoint listens only on loopback' $false ('port ' + $config.RendererPort + ' is not listening')
    Add-Result 'renderer debug port is owned by test processes' $false 'no listener'
}

$targets = Get-DshTestRendererTargets -Config $config
$appPages = @()
if ($null -ne $targets) {
    $appPages = @($targets | Where-Object { $_.type -eq 'page' -and [string]$_.url -like 'dsh-app://*' })
}
Add-Result 'Desktop renderer page is loaded' ($appPages.Count -gt 0) $(if ($appPages.Count -gt 0) { [string]$appPages[0].url } else { 'no dsh-app:// page target on port ' + $config.RendererPort })

# 5. Isolated state was actually initialized by the test Desktop.
$profileManifest = Join-Path $config.Home 'profiles\desktop\package.json'
Add-Result 'Desktop profile was initialized inside DSH_TEST\desktop-home' (Test-Path -LiteralPath $profileManifest) $profileManifest
$userDataEntries = 0
if (Test-Path -LiteralPath $config.UserData) {
    $userDataEntries = @(Get-ChildItem -LiteralPath $config.UserData -Force -ErrorAction SilentlyContinue).Count
}
Add-Result 'Electron userData was populated inside DSH_TEST\electron-data' ($userDataEntries -gt 0) ($config.UserData + ' (' + $userDataEntries + ' top-level entries)')

# 6. The whole DSH_TEST is git-ignored in this project.
$ignoreOk = $false
if ($null -ne $git) {
    & $git.Source -C $config.ProjectRoot check-ignore -q -- 'DSH_TEST\src\deepseek-harness\package.json' 2>$null
    $ignoreOk = ($LASTEXITCODE -eq 0)
}
Add-Result 'DSH_TEST is ignored by git' $ignoreOk ('.gitignore rule /DSH_TEST/')

Write-Host ''
Write-Host ('=== ' + $passed + ' passed, ' + $failures.Count + ' failed ===')
if ($failures.Count -gt 0) {
    foreach ($item in $failures) { Write-Host ('FAILED: ' + $item) }
    exit 1
}
exit 0
