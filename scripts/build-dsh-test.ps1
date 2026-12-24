#requires -Version 5.1
<#
.SYNOPSIS
  Builds the official DSH Desktop development artifacts in DSH_TEST\src\deepseek-harness.
.DESCRIPTION
  Runs pnpm install --frozen-lockfile when -Install is given, then build:artifacts and the
  Electron shell build. Output goes to DSH_TEST\logs\build-<timestamp>.log. The launcher
  scripts do not rebuild automatically; run this after a fresh setup or source change.
#>
[CmdletBinding()]
param(
    [switch]$Install,
    [switch]$SkipDesktop
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_dsh-test-env.ps1')

$config = Get-DshTestConfig
if (-not (Test-Path -LiteralPath (Join-Path $config.Checkout 'package.json'))) {
    Write-Host ("[DSH_TEST] FAILED: missing checkout " + $config.Checkout + "; run setup first.")
    exit 1
}
if (-not (Test-Path -LiteralPath $config.PnpmEntry)) {
    Write-Host ("[DSH_TEST] FAILED: missing local pnpm " + $config.PnpmEntry + "; run setup first.")
    exit 1
}
if (-not (Test-Path -LiteralPath $config.Logs)) {
    New-Item -ItemType Directory -Force -Path $config.Logs | Out-Null
}

$stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
$log = Join-Path $config.Logs ('build-' + $stamp + '.log')
$exitCode = 0
$saved = Save-DshTestEnvironment
try {
    Set-DshTestBuildEnvironment -Config $config
    Write-Host ("[DSH_TEST] checkout: " + $config.Checkout)
    Write-Host ("[DSH_TEST] node    : " + $config.Node)
    Write-Host ("[DSH_TEST] pnpm    : " + $config.PnpmEntry)
    Write-Host ("[DSH_TEST] log     : " + $log)

    if ($Install) {
        Write-Host '[DSH_TEST] installing dependencies (pnpm install --frozen-lockfile) ...'
        $env:CI = 'true'
        $installExit = Invoke-DshTestPnpm -Config $config -Arguments @('install', '--frozen-lockfile') -LogPath $log
        if ($installExit -ne 0) {
            Write-Host ("[DSH_TEST] FAILED: pnpm install exited " + $installExit + " (see " + $log + ")")
            if (Test-Path -LiteralPath $log) {
                Get-Content -LiteralPath $log -Tail 25 | ForEach-Object { Write-Host ('  ' + $_) }
            }
            $exitCode = $installExit
        }
    }

    if ($exitCode -eq 0) {
        Write-Host '[DSH_TEST] building host and package artifacts (build:artifacts) ...'
        $artifactsExit = Invoke-DshTestPnpm -Config $config -Arguments @('run', 'build:artifacts') -LogPath $log
        if ($artifactsExit -ne 0) {
            Write-Host ("[DSH_TEST] FAILED: build:artifacts exited " + $artifactsExit + " (see " + $log + ")")
            if (Test-Path -LiteralPath $log) {
                Get-Content -LiteralPath $log -Tail 35 | ForEach-Object { Write-Host ('  ' + $_) }
            }
            $exitCode = $artifactsExit
        }
    }

    if ($exitCode -eq 0 -and -not $SkipDesktop) {
        Write-Host '[DSH_TEST] building the Electron shell (@deepseek-ai/dsh-desktop) ...'
        $desktopExit = Invoke-DshTestPnpm -Config $config -Arguments @('--filter', '@deepseek-ai/dsh-desktop', 'run', 'build') -LogPath $log
        if ($desktopExit -ne 0) {
            Write-Host ("[DSH_TEST] FAILED: desktop build exited " + $desktopExit + " (see " + $log + ")")
            if (Test-Path -LiteralPath $log) {
                Get-Content -LiteralPath $log -Tail 35 | ForEach-Object { Write-Host ('  ' + $_) }
            }
            $exitCode = $desktopExit
        }
    }
}
finally {
    Restore-DshTestEnvironment -Saved $saved
}

if ($exitCode -eq 0) {
    $required = if ($SkipDesktop) {
        @((Join-Path $config.Checkout 'apps\desktop-host\lib\index.js'), (Join-Path $config.Checkout 'apps\cli\lib\bin.js'))
    } else {
        Get-DshTestRequiredArtifacts -Config $config
    }
    foreach ($artifact in $required) {
        if (-not (Test-Path -LiteralPath $artifact)) {
            Write-Host ("[DSH_TEST] FAILED: missing artifact " + $artifact)
            $exitCode = 1
        }
    }
}

if ($exitCode -eq 0) {
    Write-Host '[DSH_TEST] build complete'
    Write-Host ("[DSH_TEST] log: " + $log)
}
exit $exitCode
