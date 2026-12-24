#requires -Version 5.1
<#
.SYNOPSIS
  Creates or repairs the project-local DSH Desktop 0.3.0-rc.5 development test environment.
.DESCRIPTION
  Clones the official deepseek-harness source at tag dsh-v0.3.0-rc.5 when missing, installs
  the pinned pnpm 11.28.5 into DSH_TEST\tools, creates isolated state directories and runs
  the initial Desktop build. Existing DSH_TEST\desktop-home, electron-data and source
  changes are left in place. Requires Node.js ^24.22.3 || >=26.13.1, git, npm and network.
#>
[CmdletBinding()]
param(
    [switch]$SkipBuild
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_dsh-test-env.ps1')

$config = Get-DshTestConfig
Write-Host ("[DSH_TEST] project root : " + $config.ProjectRoot)
Write-Host ("[DSH_TEST] environment  : " + $config.Root)

foreach ($directory in @($config.Root, $config.Tools, $config.Logs, $config.State, $config.Home, $config.UserData)) {
    if (-not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Force -Path $directory | Out-Null
    }
}

if (-not (Test-Path -LiteralPath (Join-Path $config.Checkout '.git'))) {
    if (Test-Path -LiteralPath $config.Checkout) {
        throw ("Checkout path exists without a .git directory: " + $config.Checkout + ". Move it aside and rerun setup.")
    }
    $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $git) { throw 'git was not found on PATH; it is required to clone the official DSH source.' }
    Write-Host ("[DSH_TEST] cloning official DSH " + $config.ExpectedTag + " (depth 1) ...")
    & $git.Source clone --depth 1 --branch $config.ExpectedTag --single-branch $config.RepoUrl $config.Checkout
    if ($LASTEXITCODE -ne 0) {
        throw ("git clone failed with exit code " + $LASTEXITCODE)
    }
}

$checkoutManifestPath = Join-Path $config.Checkout 'package.json'
if (-not (Test-Path -LiteralPath $checkoutManifestPath)) {
    throw ("Missing checkout manifest: " + $checkoutManifestPath)
}
$checkoutManifest = Get-Content -LiteralPath $checkoutManifestPath -Raw | ConvertFrom-Json
if ([string]$checkoutManifest.name -ne '@deepseek-ai/dsh-root' -or [string]$checkoutManifest.version -ne $config.ExpectedVersion) {
    throw ("Unexpected checkout: " + $checkoutManifest.name + "@" + $checkoutManifest.version + "; expected @deepseek-ai/dsh-root@" + $config.ExpectedVersion)
}
$gitCommand = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($null -eq $gitCommand) { throw 'git was not found on PATH.' }
$head = [string](& $gitCommand.Source -C $config.Checkout rev-parse HEAD | Select-Object -First 1)
$head = $head.Trim()
if ($head -ne $config.ExpectedCommit) {
    throw ("Checkout HEAD " + $head + " does not match " + $config.ExpectedTag + " (" + $config.ExpectedCommit + "). Restore the pinned checkout before setup.")
}
$dirty = @(& $gitCommand.Source -C $config.Checkout status --porcelain)
if ($dirty.Count -gt 0) {
    Write-Host ("[DSH_TEST] NOTE: checkout has " + $dirty.Count + " local change(s); the build includes them.")
}

$toolsManifest = [ordered]@{
    name = 'dsh-pote-dsh-test-tools'
    private = $true
    description = 'Project-local toolchain for the dsh-pote DSH Desktop development test environment.'
    dependencies = [ordered]@{
        pnpm = $config.PnpmVersion
    }
}
$toolsJson = ($toolsManifest | ConvertTo-Json -Depth 5) + [Environment]::NewLine
[System.IO.File]::WriteAllText(
    (Join-Path $config.Tools 'package.json'),
    $toolsJson,
    [System.Text.UTF8Encoding]::new($false)
)

if (-not (Test-Path -LiteralPath $config.PnpmEntry)) {
    $npm = Get-Command npm -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $npm) { throw 'npm was not found on PATH; it is required once to install the pinned local pnpm.' }
    Write-Host ("[DSH_TEST] installing local pnpm " + $config.PnpmVersion + " ...")
    & $npm.Source install --prefix $config.Tools --cache $config.NpmCache --no-fund --no-audit --loglevel=error
    if ($LASTEXITCODE -ne 0) { throw ("npm install of the local pnpm failed with exit code " + $LASTEXITCODE) }
}
$pnpmVersion = [string](& $config.Node $config.PnpmEntry --version 2>$null | Select-Object -First 1)
if ($pnpmVersion.Trim() -ne $config.PnpmVersion) {
    throw ("Unexpected local pnpm version: " + $pnpmVersion + "; expected " + $config.PnpmVersion)
}

if (-not $SkipBuild) {
    Write-Host '[DSH_TEST] building the official Desktop artifacts (this can take several minutes) ...'
    & (Join-Path $PSScriptRoot 'build-dsh-test.ps1') -Install
    if ($LASTEXITCODE -ne 0) {
        Write-Host ("[DSH_TEST] FAILED: build-dsh-test.ps1 exited " + $LASTEXITCODE)
        exit 1
    }
}

Write-Host '[DSH_TEST] setup complete'
Write-Host ("  DSH version : " + $config.ExpectedVersion + " (" + $config.ExpectedTag + ")")
Write-Host ("  Checkout    : " + $config.Checkout)
Write-Host ("  DSH_HOME    : " + $config.Home)
Write-Host ("  userData    : " + $config.UserData)
Write-Host '[DSH_TEST] start the isolated Desktop with scripts\start-dsh-test.ps1'
exit 0
