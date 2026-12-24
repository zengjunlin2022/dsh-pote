# Shared configuration and helpers for the dsh-pote project-local DSH Desktop
# 0.3.0-rc.5 development test environment under <project>\DSH_TEST.
#
# Console text stays ASCII so Windows PowerShell and PowerShell 7 agree on it.

Set-StrictMode -Version 1.0
$ErrorActionPreference = 'Stop'

function Resolve-DshTestNode {
    $nodeCommand = Get-Command node -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $nodeCommand) {
        throw 'node is not on PATH; Node.js ^24.22.3 || >=26.13.1 is required'
    }
    $nodeExe = $nodeCommand.Source
    $versionOutput = & $nodeExe --version 2>$null
    $exitCode = $LASTEXITCODE
    $versionText = [string]($versionOutput | Select-Object -First 1)
    $match = [regex]::Match($versionText, '^v?(\d+)\.(\d+)\.(\d+)')
    if ($exitCode -ne 0 -or -not $match.Success) {
        throw "cannot read the Node.js version from $nodeExe"
    }
    $major = [int]$match.Groups[1].Value
    $minor = [int]$match.Groups[2].Value
    $patch = [int]$match.Groups[3].Value
    $supported =
        ($major -eq 24 -and ($minor -gt 22 -or ($minor -eq 22 -and $patch -ge 3))) -or
        ($major -eq 26 -and ($minor -gt 13 -or ($minor -eq 13 -and $patch -ge 1))) -or
        ($major -gt 26)
    if (-not $supported) {
        throw "Node $versionText is not supported; DSH 0.3.0-rc.5 requires ^24.22.3 || >=26.13.1"
    }
    return $nodeExe
}

function Get-DshTestConfig {
    $projectRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
    $root = Join-Path $projectRoot 'DSH_TEST'
    $tools = Join-Path $root 'tools'
    $state = Join-Path $root 'state'
    $logs = Join-Path $root 'logs'
    [pscustomobject]@{
        ProjectRoot        = $projectRoot
        Root               = $root
        Checkout           = Join-Path $root 'src\deepseek-harness'
        Home               = Join-Path $root 'desktop-home'
        UserData           = Join-Path $root 'electron-data'
        Tools              = $tools
        LocalBin           = Join-Path $tools 'node_modules\.bin'
        PnpmEntry          = Join-Path $tools 'node_modules\pnpm\bin\pnpm.cjs'
        PnpmStore          = Join-Path $tools 'pnpm-store'
        NpmCache           = Join-Path $tools 'npm-cache'
        Logs               = $logs
        State              = $state
        StateFile          = Join-Path $state 'test-desktop.json'
        LauncherLog        = Join-Path $logs 'desktop-dev.out.log'
        LauncherErrLog     = Join-Path $logs 'desktop-dev.err.log'
        Node               = (Resolve-DshTestNode)
        ExpectedTag        = 'dsh-v0.3.0-rc.5'
        ExpectedVersion    = '0.3.0-rc.5'
        ExpectedCommit     = '42235f1263a2e7bd2e07617d27f498dcbb77a261'
        PnpmVersion        = '11.28.5'
        RepoUrl            = 'https://github.com/deepseek-ai/deepseek-harness.git'
        MainInspectPort    = 19429
        RendererPort       = 19422
        HostInspectPort    = 19430
        FormalHome         = (Join-Path $env:USERPROFILE '.dsh')
        FormalUserData     = (Join-Path $env:APPDATA '@deepseek-ai\dsh-desktop')
    }
}

function Invoke-DshTestPnpm {
    param(
        [Parameter(Mandatory)][pscustomobject]$Config,
        [Parameter(Mandatory)][string[]]$Arguments,
        [string]$WorkingDirectory = '',
        [Parameter(Mandatory)][string]$LogPath
    )
    if ($WorkingDirectory -eq '') { $WorkingDirectory = $Config.Checkout }
    Push-Location -LiteralPath $WorkingDirectory
    try {
        & $Config.Node $Config.PnpmEntry @Arguments *>> $LogPath
        return $LASTEXITCODE
    }
    finally {
        Pop-Location
    }
}

function Clear-DshTestDshVariables {
    foreach ($entry in @(Get-ChildItem -Path Env:)) {
        if ($entry.Name -like 'DSH_*') {
            Set-Item -Path ('Env:' + $entry.Name) -Value $null -ErrorAction SilentlyContinue
        }
    }
}

function Save-DshTestEnvironment {
    param([string[]]$ExtraNames = @('ELECTRON_RUN_AS_NODE', 'npm_config_store_dir', 'CI'))
    $dshValues = @{}
    foreach ($entry in @(Get-ChildItem -Path Env:)) {
        if ($entry.Name -like 'DSH_*') { $dshValues[$entry.Name] = $entry.Value }
    }
    $extraValues = @{}
    foreach ($name in $ExtraNames) {
        $extraValues[$name] = [System.Environment]::GetEnvironmentVariable($name, 'Process')
    }
    return [pscustomobject]@{
        Path       = [System.Environment]::GetEnvironmentVariable('PATH', 'Process')
        Dsh        = $dshValues
        Extra      = $extraValues
        ExtraNames = $ExtraNames
    }
}

function Restore-DshTestEnvironment {
    param([Parameter(Mandatory)][pscustomobject]$Saved)
    Clear-DshTestDshVariables
    foreach ($name in $Saved.Dsh.Keys) {
        Set-Item -Path ('Env:' + $name) -Value $Saved.Dsh[$name] -ErrorAction SilentlyContinue
    }
    foreach ($name in $Saved.ExtraNames) {
        Set-Item -Path ('Env:' + $name) -Value $Saved.Extra[$name] -ErrorAction SilentlyContinue
    }
    Set-Item -Path 'Env:PATH' -Value $Saved.Path
}

function Set-DshTestBuildEnvironment {
    param([Parameter(Mandatory)][pscustomobject]$Config)
    Clear-DshTestDshVariables
    Set-Item -Path 'Env:ELECTRON_RUN_AS_NODE' -Value $null -ErrorAction SilentlyContinue
    $currentPath = [System.Environment]::GetEnvironmentVariable('PATH', 'Process')
    $env:PATH = $Config.LocalBin + [System.IO.Path]::PathSeparator + $currentPath
    $env:npm_config_store_dir = $Config.PnpmStore
}

function Set-DshTestDesktopEnvironment {
    param([Parameter(Mandatory)][pscustomobject]$Config)
    Clear-DshTestDshVariables
    Set-Item -Path 'Env:ELECTRON_RUN_AS_NODE' -Value $null -ErrorAction SilentlyContinue
    $currentPath = [System.Environment]::GetEnvironmentVariable('PATH', 'Process')
    $env:PATH = $Config.LocalBin + [System.IO.Path]::PathSeparator + $currentPath
    $env:npm_config_store_dir = $Config.PnpmStore
    $env:DSH_HOME = $Config.Home
    $env:DSH_DESKTOP_USER_DATA_DIR = $Config.UserData
    $env:DSH_DESKTOP_MAIN_INSPECT_PORT = [string]$Config.MainInspectPort
    $env:DSH_DESKTOP_RENDERER_DEBUG_PORT = [string]$Config.RendererPort
    $env:DSH_DESKTOP_HOST_INSPECT_PORT = [string]$Config.HostInspectPort
    $env:DSH_DESKTOP_OPEN_DEVTOOLS = '0'
}

function Get-DshTestProcessSnapshot {
    Get-CimInstance -ClassName Win32_Process -ErrorAction Stop |
        Select-Object ProcessId, ParentProcessId, Name, ExecutablePath, CommandLine, CreationDate
}

function Get-DshTestAncestorChain {
    param(
        [Parameter(Mandatory)][object[]]$Snapshot,
        [Parameter(Mandatory)][int]$ProcessId
    )
    $byId = @{}
    foreach ($item in $Snapshot) { $byId[[int]$item.ProcessId] = $item }
    $chain = @()
    $current = $ProcessId
    $guard = 0
    while ($byId.ContainsKey($current) -and $guard -lt 64) {
        $chain += $byId[$current]
        $current = [int]$byId[$current].ParentProcessId
        if ($current -eq 0) { break }
        $guard += 1
    }
    return $chain
}

function Test-DshTestOwnedProcess {
    param(
        [Parameter(Mandatory)]$Process,
        [Parameter(Mandatory)][string]$Root
    )
    $prefix = $Root.TrimEnd('\') + '\'
    $executable = [string]$Process.ExecutablePath
    if ($executable -ne '' -and $executable.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $true
    }
    $commandLine = [string]$Process.CommandLine
    if ($commandLine -ne '' -and $commandLine.IndexOf($prefix, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
        return $true
    }
    return $false
}

function Get-DshTestOwnedProcesses {
    param(
        [Parameter(Mandatory)][pscustomobject]$Config,
        [Parameter(Mandatory)][AllowEmptyCollection()][int[]]$ExcludeIds
    )
    $snapshot = Get-DshTestProcessSnapshot
    $ids = @()
    foreach ($item in $snapshot) {
        if ($ExcludeIds -contains [int]$item.ProcessId) { continue }
        if (Test-DshTestOwnedProcess -Process $item -Root $Config.Root) {
            $ids += [int]$item.ProcessId
        }
    }
    return [pscustomobject]@{ Snapshot = $snapshot; Ids = $ids }
}

function Get-DshTestProcessDepth {
    param(
        [Parameter(Mandatory)][object[]]$Snapshot,
        [Parameter(Mandatory)][int]$ProcessId
    )
    return (Get-DshTestAncestorChain -Snapshot $Snapshot -ProcessId $ProcessId).Count
}

function Get-DshTestState {
    param([Parameter(Mandatory)][pscustomobject]$Config)
    if (-not (Test-Path -LiteralPath $Config.StateFile)) { return $null }
    try { return (Get-Content -LiteralPath $Config.StateFile -Raw | ConvertFrom-Json) } catch { return $null }
}

function Save-DshTestState {
    param(
        [Parameter(Mandatory)][pscustomobject]$Config,
        [Parameter(Mandatory)]$State
    )
    if (-not (Test-Path -LiteralPath $Config.State)) {
        New-Item -ItemType Directory -Force -Path $Config.State | Out-Null
    }
    $State | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $Config.StateFile -Encoding utf8
}

function Test-DshTestRecordedProcess {
    param(
        [Parameter(Mandatory)]$State,
        [Parameter(Mandatory)][object[]]$Snapshot
    )
    if ($null -eq $State) { return $false }
    $pidProperty = $State.PSObject.Properties['pid']
    $createdProperty = $State.PSObject.Properties['pidCreationTime']
    if ($null -eq $pidProperty -or $null -eq $createdProperty) { return $false }
    if ($null -eq $pidProperty.Value -or [string]$createdProperty.Value -eq '') { return $false }
    $recordedPid = [int]$pidProperty.Value
    $current = $Snapshot | Where-Object { [int]$_.ProcessId -eq $recordedPid } | Select-Object -First 1
    if ($null -eq $current) { return $false }
    $recorded = [datetime]::Parse([string]$createdProperty.Value, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind)
    $actual = [datetime]$current.CreationDate
    if ($actual.Kind -eq [System.DateTimeKind]::Unspecified) { $actual = [datetime]::SpecifyKind($actual, [System.DateTimeKind]::Local) }
    return ([math]::Abs(($actual.ToUniversalTime() - $recorded.ToUniversalTime()).TotalSeconds) -lt 2)
}

function Get-DshTestRendererTargets {
    param(
        [Parameter(Mandatory)][pscustomobject]$Config,
        [int]$TimeoutMilliseconds = 2000
    )
    try {
        $seconds = [math]::Max(1, [int]($TimeoutMilliseconds / 1000))
        $response = Invoke-WebRequest -Uri ("http://127.0.0.1:" + $Config.RendererPort + '/json/list') -TimeoutSec $seconds -UseBasicParsing
        if ([string]::IsNullOrWhiteSpace([string]$response.Content)) { return $null }
        return ($response.Content | ConvertFrom-Json)
    }
    catch {
        return $null
    }
}

function Stop-DshTestVerifiedProcess {
    param(
        [Parameter(Mandatory)][int]$ProcessId,
        [Parameter(Mandatory)][datetime]$CreationDateUtc
    )
    $live = Get-CimInstance -ClassName Win32_Process -Filter ("ProcessId = " + $ProcessId) -ErrorAction SilentlyContinue
    if ($null -eq $live) { return $false }
    $created = [datetime]$live.CreationDate
    if ($created.Kind -eq [System.DateTimeKind]::Unspecified) {
        $created = [datetime]::SpecifyKind($created, [System.DateTimeKind]::Local)
    }
    if ([math]::Abs(($created.ToUniversalTime() - $CreationDateUtc).TotalSeconds) -ge 2) {
        Write-Host ("[DSH_TEST] skip pid " + $ProcessId + ": its creation time changed (pid reuse)")
        return $false
    }
    Stop-Process -Id $ProcessId -Force -ErrorAction SilentlyContinue
    return $true
}

function Get-DshTestRequiredArtifacts {
    param([Parameter(Mandatory)][pscustomobject]$Config)
    return @(
        (Join-Path $Config.Checkout 'apps\desktop\lib\main.js'),
        (Join-Path $Config.Checkout 'apps\desktop-host\lib\index.js'),
        (Join-Path $Config.Checkout 'apps\cli\lib\bin.js')
    )
}
