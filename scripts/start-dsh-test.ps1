#requires -Version 5.1
<#
.SYNOPSIS
  Starts the isolated DSH Desktop development instance for this project.
.DESCRIPTION
  Uses the official `pnpm run start:desktop` entry from the built DSH 0.3.0-rc.5 checkout.
  The launched process tree gets DSH_HOME=<project>\DSH_TEST\desktop-home,
  DSH_DESKTOP_USER_DATA_DIR=<project>\DSH_TEST\electron-data and project-specific debug
  ports (main 19429, renderer 19422, host 19430). It never builds automatically. If the
  official launcher hits its transient Windows EBUSY error while recreating the disposable
  development project, the launch is retried automatically a bounded number of times.
#>
[CmdletBinding()]
param(
    [int]$TimeoutSeconds = 600,
    [ValidateRange(1, 10)]
    [int]$MaxAttempts = 4
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_dsh-test-env.ps1')

$config = Get-DshTestConfig
Write-Host ("[DSH_TEST] root: " + $config.Root)

if (-not (Test-Path -LiteralPath (Join-Path $config.Checkout 'package.json'))) {
    Write-Host ("[DSH_TEST] FAILED: missing checkout " + $config.Checkout + "; run setup and build first.")
    exit 1
}
if (-not (Test-Path -LiteralPath $config.PnpmEntry)) {
    Write-Host ("[DSH_TEST] FAILED: missing local pnpm " + $config.PnpmEntry + "; run setup first.")
    exit 1
}
foreach ($artifact in (Get-DshTestRequiredArtifacts -Config $config)) {
    if (-not (Test-Path -LiteralPath $artifact)) {
        Write-Host ("[DSH_TEST] FAILED: missing build artifact " + $artifact + "; run scripts\build-dsh-test.ps1 first.")
        exit 1
    }
}

$snapshot = Get-DshTestProcessSnapshot
$selfChain = Get-DshTestAncestorChain -Snapshot $snapshot -ProcessId $PID
$excludeIds = @($selfChain | ForEach-Object { [int]$_.ProcessId })
$owned = Get-DshTestOwnedProcesses -Config $config -ExcludeIds $excludeIds
$ownedElectron = @()
foreach ($id in $owned.Ids) {
    $entry = $owned.Snapshot | Where-Object { [int]$_.ProcessId -eq [int]$id } | Select-Object -First 1
    if ($null -ne $entry -and [string]$entry.Name -eq 'electron.exe') { $ownedElectron += [int]$id }
}
if ($ownedElectron.Count -gt 0) {
    Write-Host ("[DSH_TEST] already running: " + $ownedElectron.Count + " test-owned electron process(es)")
    Write-Host ("[DSH_TEST] DSH_HOME=" + $config.Home)
    Write-Host '[DSH_TEST] use scripts\status-dsh-test.ps1 or scripts\stop-dsh-test.ps1'
    exit 0
}
if ($owned.Ids.Count -gt 0) {
    Write-Host ("[DSH_TEST] found " + $owned.Ids.Count + " test-owned process(es) without a running Electron; inspect with status or stop them first:")
    foreach ($entry in $owned.Snapshot) {
        if ($owned.Ids -contains [int]$entry.ProcessId) {
            Write-Host ("  pid " + $entry.ProcessId + " " + $entry.Name)
        }
    }
    exit 1
}

foreach ($directory in @($config.Home, $config.UserData, $config.Logs, $config.State)) {
    if (-not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Force -Path $directory | Out-Null
    }
}

for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
    if ($attempt -gt 1) {
        $delaySeconds = [Math]::Min(5, $attempt)
        Write-Host ('[DSH_TEST] retry attempt ' + $attempt + '/' + $MaxAttempts + ' in ' + $delaySeconds + 's ...')
        Start-Sleep -Seconds $delaySeconds
        $retrySnapshot = Get-DshTestProcessSnapshot
        $retryChain = Get-DshTestAncestorChain -Snapshot $retrySnapshot -ProcessId $PID
        $retryExcludeIds = @($retryChain | ForEach-Object { [int]$_.ProcessId })
        $retryOwned = Get-DshTestOwnedProcesses -Config $config -ExcludeIds $retryExcludeIds
        if ($retryOwned.Ids.Count -gt 0) {
            Write-Host ('[DSH_TEST] cannot retry: ' + $retryOwned.Ids.Count + ' test-owned process(es) remain; run scripts\stop-dsh-test.ps1 first')
            exit 1
        }
    }

    # Truncate fixed logs so a readiness or failure report only reflects this attempt.
    Set-Content -LiteralPath $config.LauncherLog -Value '' -Encoding ascii
    Set-Content -LiteralPath $config.LauncherErrLog -Value '' -Encoding ascii

    $saved = Save-DshTestEnvironment
    $process = $null
    $startedAt = (Get-Date).ToUniversalTime().ToString('o')
    try {
        Set-DshTestDesktopEnvironment -Config $config
        if ($attempt -eq 1) {
            Write-Host '[DSH_TEST] environment for the child process tree:'
            Write-Host ("  DSH_HOME                        = " + $env:DSH_HOME)
            Write-Host ("  DSH_DESKTOP_USER_DATA_DIR       = " + $env:DSH_DESKTOP_USER_DATA_DIR)
            Write-Host ("  DSH_DESKTOP_MAIN_INSPECT_PORT   = " + $env:DSH_DESKTOP_MAIN_INSPECT_PORT)
            Write-Host ("  DSH_DESKTOP_RENDERER_DEBUG_PORT = " + $env:DSH_DESKTOP_RENDERER_DEBUG_PORT)
            Write-Host ("  DSH_DESKTOP_HOST_INSPECT_PORT   = " + $env:DSH_DESKTOP_HOST_INSPECT_PORT)
            Write-Host ("  DSH_DESKTOP_OPEN_DEVTOOLS       = " + $env:DSH_DESKTOP_OPEN_DEVTOOLS)
        }

        $pnpmArgument = '"' + $config.PnpmEntry + '"'
        $process = Start-Process -FilePath $config.Node `
            -ArgumentList @($pnpmArgument, 'run', 'start:desktop') `
            -WorkingDirectory $config.Checkout `
            -RedirectStandardOutput $config.LauncherLog `
            -RedirectStandardError $config.LauncherErrLog `
            -WindowStyle Hidden `
            -PassThru

        $launcher = Get-CimInstance -ClassName Win32_Process -Filter ('ProcessId = ' + $process.Id) -ErrorAction SilentlyContinue
        $creation = $null
        if ($null -ne $launcher) {
            $created = [datetime]$launcher.CreationDate
            if ($created.Kind -eq [System.DateTimeKind]::Unspecified) {
                $created = [datetime]::SpecifyKind($created, [System.DateTimeKind]::Local)
            }
            $creation = $created.ToUniversalTime().ToString('o')
        }
        Save-DshTestState -Config $config -State ([pscustomobject]@{
                kind            = 'dsh-pote-desktop-test'
                pid             = $process.Id
                pidCreationTime = $creation
                startedAt       = $startedAt
                dshHome         = $config.Home
                userData        = $config.UserData
                rendererPort    = $config.RendererPort
                mainInspectPort = $config.MainInspectPort
                hostInspectPort = $config.HostInspectPort
                log             = $config.LauncherLog
                errLog          = $config.LauncherErrLog
            })
    }
    finally {
        Restore-DshTestEnvironment -Saved $saved
    }

    Write-Host ('[DSH_TEST] launcher pid ' + $process.Id + ', waiting for the renderer on port ' + $config.RendererPort + ' ...')
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $ready = $false
    $launcherExit = $null
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 1000
        if ($process.HasExited) {
            $launcherExit = $process.ExitCode
            Write-Host ('[DSH_TEST] launcher exited with code ' + $launcherExit)
            break
        }
        $targets = Get-DshTestRendererTargets -Config $config
        if ($null -ne $targets) {
            $pages = @($targets | Where-Object { $_.type -eq 'page' -and [string]$_.url -like 'dsh-app://*' })
            if ($pages.Count -gt 0) {
                $ready = $true
                break
            }
        }
    }

    if ($ready) {
        Write-Host '[DSH_TEST] READY'
        Write-Host ('  launcher pid : ' + $process.Id)
        Write-Host ('  DSH_HOME     : ' + $config.Home)
        Write-Host ('  userData     : ' + $config.UserData)
        Write-Host ('  renderer CDP : http://127.0.0.1:' + $config.RendererPort + '/json/list')
        Write-Host ('  stdout log   : ' + $config.LauncherLog)
        Write-Host ('  stderr log   : ' + $config.LauncherErrLog)
        Write-Host '[DSH_TEST] The Electron window is independent of this shell; no model credential is provided by the script.'
        exit 0
    }

    $errText = ''
    if (Test-Path -LiteralPath $config.LauncherErrLog) {
        $errText = [string](Get-Content -LiteralPath $config.LauncherErrLog -Raw -ErrorAction SilentlyContinue)
    }
    $transientRebuildError =
        ($null -ne $launcherExit) -and
        ($errText -match 'EBUSY: resource busy or locked, symlink') -and
        ($errText -match '\.desktop-build.*development.*project')
    if ($transientRebuildError -and $attempt -lt $MaxAttempts) {
        Write-Host '[DSH_TEST] detected the known transient Windows EBUSY while the official launcher rebuilt its disposable project; retrying automatically.'
        continue
    }

    Write-Host '[DSH_TEST] FAILED: the Desktop renderer did not become ready.'
    Write-Host ('[DSH_TEST] stdout log: ' + $config.LauncherLog)
    Write-Host ('[DSH_TEST] stderr log: ' + $config.LauncherErrLog)
    if (Test-Path -LiteralPath $config.LauncherLog) {
        Get-Content -LiteralPath $config.LauncherLog -Tail 25 | ForEach-Object { Write-Host ('  out: ' + $_) }
    }
    if (Test-Path -LiteralPath $config.LauncherErrLog) {
        Get-Content -LiteralPath $config.LauncherErrLog -Tail 25 | ForEach-Object { Write-Host ('  err: ' + $_) }
    }
    Write-Host '[DSH_TEST] if test-owned processes remain, run scripts\stop-dsh-test.ps1 before retrying.'
    exit 1
}

Write-Host ('[DSH_TEST] FAILED: launch was not ready after ' + $MaxAttempts + ' attempt(s).')
exit 1
