#requires -Version 5.1
<#
.SYNOPSIS
  Installs or lists plugins in the project-local Desktop test profile.
.DESCRIPTION
  Stops nothing automatically: the test Desktop must be stopped first because it owns
  DSH_TEST\desktop-home\profiles\desktop while running. The profile must have been
  initialized by one prior test Desktop launch. Uses the development checkout's
  Desktop CLI carrier bridge and the project-local pnpm only.
#>
[CmdletBinding()]
param(
    [string]$Spec = '',
    [switch]$List
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_dsh-test-env.ps1')

$config = Get-DshTestConfig
if ($Spec -eq '') { $Spec = $config.ProjectRoot }

$snapshot = Get-DshTestProcessSnapshot
$selfChain = Get-DshTestAncestorChain -Snapshot $snapshot -ProcessId $PID
$excludeIds = @($selfChain | ForEach-Object { [int]$_.ProcessId })
$owned = Get-DshTestOwnedProcesses -Config $config -ExcludeIds $excludeIds
if ($owned.Ids.Count -gt 0) {
    Write-Host ('[DSH_TEST] the test Desktop is running (' + $owned.Ids.Count + ' test-owned process(es)); stop it first with scripts\stop-dsh-test.ps1')
    exit 1
}

$profileManifest = Join-Path $config.Home 'profiles\desktop\package.json'
if (-not (Test-Path -LiteralPath $profileManifest)) {
    Write-Host ('[DSH_TEST] the test desktop profile is not initialized: start the test Desktop once, stop it, then retry (' + $profileManifest + ')')
    exit 1
}

$bridge = Join-Path $PSScriptRoot 'dsh-desktop-cli.mjs'
$saved = Save-DshTestEnvironment
$exitCode = 0
try {
    Clear-DshTestDshVariables
    Set-Item -Path 'Env:ELECTRON_RUN_AS_NODE' -Value $null -ErrorAction SilentlyContinue
    $env:DSH_HOME = $config.Home
    $env:DSH_DESKTOP_USER_DATA_DIR = $config.UserData
    $env:PATH = $config.LocalBin + [System.IO.Path]::PathSeparator + [System.Environment]::GetEnvironmentVariable('PATH', 'Process')

    if ($List) {
        Write-Host '[DSH_TEST] installed packages in the test desktop profile:'
        & $config.Node $bridge plugin --profile desktop list
    }
    else {
        Write-Host ('[DSH_TEST] installing ' + $Spec + ' into the test desktop profile ...')
        & $config.Node $bridge plugin --profile desktop add $Spec
    }
    $exitCode = $LASTEXITCODE
}
finally {
    Restore-DshTestEnvironment -Saved $saved
}

if ($exitCode -ne 0) {
    Write-Host ('[DSH_TEST] FAILED: Desktop profile package command exited ' + $exitCode)
    exit $exitCode
}

if ($List) {
    $profileData = Get-Content -LiteralPath $profileManifest -Raw | ConvertFrom-Json
    $dependencyNames = @()
    if ($null -ne $profileData.PSObject.Properties['dependencies'] -and $null -ne $profileData.dependencies) {
        $dependencyNames = @($profileData.dependencies.PSObject.Properties | ForEach-Object { $_.Name + '=' + $_.Value })
    }
    if ($dependencyNames.Count -gt 0) {
        Write-Host ('[DSH_TEST] profile dependencies: ' + ($dependencyNames -join '; '))
    }
    else {
        Write-Host '[DSH_TEST] profile dependencies: (none)'
    }
}

if (-not $List) {
    Write-Host ('[DSH_TEST] profile manifest updated: ' + $profileManifest)
    Write-Host '[DSH_TEST] start the test Desktop again to load the plugin (scripts\start-dsh-test.ps1)'
}
exit 0
