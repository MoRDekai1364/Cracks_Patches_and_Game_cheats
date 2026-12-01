<#
.SYNOPSIS
    Download Studio All-in-One Installer, Patcher & Unpatcher
.DESCRIPTION
    Three modes:
      - InstallAndPatch (auto when DownloadStudioSetup.exe is next to this script
        or passed via -SetupPath): stops Download Studio, runs the installer,
        and applies all patches automatically.
      - PatchOnly (auto when run inside the Download Studio install folder or
        with -PatchOnly): patches the existing installation in place.
      - Unpatch (-Unpatch): removes Companion v2, startup hook, scheduled task,
        and restores original Wi-Fi, power, DNS, and daemon settings.
.PARAMETER SetupPath
    Optional explicit path to DownloadStudioSetup.exe.
.PARAMETER PatchOnly
    Force patch-only mode even if DownloadStudioSetup.exe is present.
.PARAMETER Unpatch
    Remove all patches and restore original Download Studio, Wi-Fi, power, and DNS state.
.PARAMETER KeepDns
    Used with -Unpatch: keep Cloudflare/Google DNS instead of resetting Wi-Fi DNS to DHCP.
.PARAMETER Silent
    Pass /S (NSIS silent install) when running DownloadStudioSetup.exe.
.PARAMETER SkipWifiTuning
    Skip Intel Wi-Fi & Cloudflare DNS tuning during patching.
.PARAMETER DryRun
    Show detected mode, paths, and actions without modifying anything.
#>
param(
    [string]$SetupPath = '',
    [switch]$PatchOnly,
    [switch]$Unpatch,
    [switch]$KeepDns,
    [switch]$Silent,
    [switch]$SkipWifiTuning,
    [switch]$DryRun,
    [string]$TargetLocalAppData = '',
    [string]$TargetAppData = ''
)

$ErrorActionPreference = 'Stop'
$scriptPath = $MyInvocation.MyCommand.Path
$scriptDir  = Split-Path -Parent $scriptPath

if (-not $TargetLocalAppData) { $TargetLocalAppData = $env:LOCALAPPDATA }
if (-not $TargetAppData)      { $TargetAppData      = $env:APPDATA }

function Find-InstallDir {
    foreach ($d in @(
        $scriptDir,
        'C:\Program Files (x86)\Download Studio',
        'C:\Program Files\Download Studio',
        (Join-Path $TargetLocalAppData 'Programs\Download Studio')
    )) {
        if ($d -and (Test-Path (Join-Path $d 'dstudio-gui.exe'))) { return $d }
    }
    return 'C:\Program Files (x86)\Download Studio'
}

function Find-Python {
    $candidates = @()
    $cmd = Get-Command python.exe -ErrorAction SilentlyContinue
    if ($cmd) { $candidates += $cmd.Source }
    $candidates += Get-ChildItem (Join-Path $TargetLocalAppData 'Programs\Python\Python3*\python.exe') -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | ForEach-Object { $_.FullName }
    $candidates += Get-ChildItem 'C:\Program Files\Python3*\python.exe', 'C:\Python3*\python.exe' -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | ForEach-Object { $_.FullName }
    foreach ($py in ($candidates | Select-Object -Unique)) {
        if ($py -and (Test-Path $py) -and ($py -notmatch 'WindowsApps')) {
            $pyw = Join-Path (Split-Path -Parent $py) 'pythonw.exe'
            if (-not (Test-Path $pyw)) { $pyw = $py }
            return @{ Py = $py; Pyw = $pyw }
        }
    }
    return $null
}

# --- Determine Mode ---
$installDir = Find-InstallDir
$hasInstall = Test-Path (Join-Path $installDir 'dstudio-gui.exe')
$localSetup = Join-Path $scriptDir 'DownloadStudioSetup.exe'
$defaultSetup = 'D:\Setup_Files\DownloadStudioSetup.exe'

$mode = 'PatchOnly'
$resolvedSetup = ''

if ($Unpatch) {
    $mode = 'Unpatch'
} elseif (-not $PatchOnly) {
    if ($SetupPath -and (Test-Path $SetupPath)) {
        $mode = 'InstallAndPatch'; $resolvedSetup = (Resolve-Path $SetupPath).Path
    } elseif (Test-Path $localSetup) {
        $mode = 'InstallAndPatch'; $resolvedSetup = $localSetup
    } elseif (-not $hasInstall -and (Test-Path $defaultSetup)) {
        $mode = 'InstallAndPatch'; $resolvedSetup = $defaultSetup
    }
}

Write-Host '====================================================================' -ForegroundColor Cyan
Write-Host '  Download Studio Patcher (Companion v2 + Wi-Fi/DNS Permanent Fix)  ' -ForegroundColor Cyan
Write-Host '====================================================================' -ForegroundColor Cyan
Write-Host "Mode        : $mode" -ForegroundColor Yellow
Write-Host "Script Dir  : $scriptDir"
Write-Host "Install Dir : $installDir (exists: $hasInstall)"
if ($resolvedSetup) { Write-Host "Setup File  : $resolvedSetup" }

if ($mode -eq 'PatchOnly' -and -not $hasInstall) {
    Write-Host 'ERROR: Download Studio is not installed and DownloadStudioSetup.exe was not found.' -ForegroundColor Red
    Write-Host 'Place this script next to DownloadStudioSetup.exe or pass -SetupPath <path>.' -ForegroundColor Red
    exit 1
}

$pyInfo = Find-Python
if ($mode -ne 'Unpatch' -and -not $pyInfo) {
    Write-Host 'ERROR: Python 3 was not found. Install Python 3 from python.org and re-run.' -ForegroundColor Red
    exit 1
}
if ($pyInfo) { Write-Host "Python      : $($pyInfo.Py)" }

if ($DryRun) {
    Write-Host ''
    Write-Host "[DryRun] Mode '$mode' validated. No files or settings were modified." -ForegroundColor Green
    exit 0
}

# --- Self-elevate via UAC if needed ---
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host 'Requesting Administrator privileges (UAC)...' -ForegroundColor Yellow
    $argList = @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$scriptPath`"",
        '-TargetLocalAppData', "`"$TargetLocalAppData`"",
        '-TargetAppData', "`"$TargetAppData`""
    )
    if ($SetupPath)      { $argList += @('-SetupPath', "`"$SetupPath`"") }
    if ($PatchOnly)      { $argList += '-PatchOnly' }
    if ($Unpatch)        { $argList += '-Unpatch' }
    if ($KeepDns)        { $argList += '-KeepDns' }
    if ($Silent)         { $argList += '-Silent' }
    if ($SkipWifiTuning) { $argList += '-SkipWifiTuning' }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $argList
    exit 0
}

$appDataDir = Join-Path $TargetLocalAppData 'Download Studio'
$optDir     = Join-Path $appDataDir 'optimizer'
$dataDir    = Join-Path $appDataDir 'data'
$startupDir = Join-Path $TargetAppData 'Microsoft\Windows\Start Menu\Programs\Startup'
$compDest   = Join-Path $optDir 'tracker_optimizer.py'

# ==========================================================================
# MODE: UNPATCH (Restore Original State)
# ==========================================================================
if ($mode -eq 'Unpatch') {
    $ErrorActionPreference = 'Continue'
    Write-Host ''
    Write-Host '[1/4] Stopping Companion v2 and restoring daemon limits...' -ForegroundColor Cyan
    Get-CimInstance Win32_Process -Filter "Name like 'python%'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -match 'tracker_optimizer\.py' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    if ($pyInfo -and (Test-Path $compDest)) {
        & $pyInfo.Py $compDest --restore 2>$null | Out-Null
    }

    Write-Host '[2/4] Removing startup hook, scheduled task, and companion files...' -ForegroundColor Cyan
    Unregister-ScheduledTask -TaskName 'DownloadStudio_WiFi_Tuning' -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item (Join-Path $startupDir 'DownloadStudio_Optimizer.vbs') -Force -ErrorAction SilentlyContinue
    foreach ($f in @(
        (Join-Path $optDir 'tracker_optimizer.py'),
        (Join-Path $optDir 'Start_Optimizer.bat'),
        (Join-Path $optDir 'Stop_Optimizer.bat'),
        (Join-Path $optDir 'Tune_WiFi_Admin.ps1'),
        (Join-Path $optDir 'Install_Permanent_WiFi_Tuning.bat'),
        (Join-Path $dataDir 'companion_state.json'),
        (Join-Path $dataDir 'wifi_tuning.log'),
        (Join-Path $dataDir 'session.dat.bak')
    )) {
        Remove-Item $f -Force -ErrorAction SilentlyContinue
    }
    Write-Host 'Removed companion scripts, startup entry, and scheduled task.' -ForegroundColor Green

    Write-Host '[3/4] Restoring original Wi-Fi, power, and DNS settings...' -ForegroundColor Cyan
    $nic = 'Wi-Fi'
    $adapterChanged = $false
    function Restore-Adv($name, $value) {
        $p = Get-NetAdapterAdvancedProperty -Name $nic -DisplayName $name -ErrorAction SilentlyContinue
        if (-not $p) { return }
        $match = $p.ValidDisplayValues | Where-Object { $_ -like "*$value*" } | Select-Object -First 1
        if ($match -and $p.DisplayValue -ne $match) {
            Set-NetAdapterAdvancedProperty -Name $nic -DisplayName $name -DisplayValue $match -NoRestart
            $script:adapterChanged = $true
            Write-Host "restored $name -> $match" -ForegroundColor Green
        }
    }
    Restore-Adv 'MIMO Power Save Mode' 'Auto SMPS'
    Restore-Adv 'Roaming Aggressiveness' 'Medium'

    # Restore original Wireless Adapter Power Saving (AC: 0 Max Perf, DC: 2 Medium Power Saving)
    powercfg /setacvalueindex SCHEME_CURRENT 19cbb8fa-5279-450e-9fac-8a3d5fedd0c1 12bbebe6-58d6-4636-95bb-3217ef867c1a 0 | Out-Null
    powercfg /setdcvalueindex SCHEME_CURRENT 19cbb8fa-5279-450e-9fac-8a3d5fedd0c1 12bbebe6-58d6-4636-95bb-3217ef867c1a 2 | Out-Null
    powercfg /setactive SCHEME_CURRENT | Out-Null

    # Re-enable AllowComputerToTurnOffDevice
    $adapter = Get-NetAdapter -Name $nic -ErrorAction SilentlyContinue
    if ($adapter) {
        $pnp = $adapter.PnPDeviceID
        Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue |
            Where-Object { $_.InstanceName -like "$pnp*" -and -not $_.Enable } | ForEach-Object {
                Set-CimInstance -InputObject $_ -Property @{ Enable = $true } -ErrorAction SilentlyContinue
                $adapterChanged = $true
            }
    }

    if (-not $KeepDns) {
        Set-DnsClientServerAddress -InterfaceAlias $nic -ResetServerAddresses -ErrorAction SilentlyContinue
        Clear-DnsClientCache -ErrorAction SilentlyContinue
        Write-Host 'Restored Wi-Fi DNS to automatic (DHCP).' -ForegroundColor Green
    } else {
        Write-Host 'Kept current Wi-Fi DNS (-KeepDns).' -ForegroundColor Gray
    }

    if ($adapterChanged) {
        Write-Host 'Restarting Wi-Fi adapter to apply restored driver settings...' -ForegroundColor Yellow
        Restart-NetAdapter -Name $nic
    }

    Write-Host '[4/4] Note: Restart Download Studio to reset any in-memory daemon RPC options.' -ForegroundColor Cyan
    Write-Host ''
    Write-Host '====================================================================' -ForegroundColor Green
    Write-Host '  Unpatch complete! Original state restored.                        ' -ForegroundColor Green
    Write-Host '====================================================================' -ForegroundColor Green
    Start-Sleep -Seconds 3
    exit 0
}

# --- Embedded payloads (base64 UTF-8) ---
$CompanionB64 = @'
IiIiCkRvd25sb2FkIFN0dWRpbyBDb21wYW5pb24gdjIgIChyZXBsYWNlcyB0cmFja2VyX29wdGltaXplciB2MSkKPT09PT09PT09
PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PQpSdW5zIHNpbGVudGx5IG5leHQgdG8g
RG93bmxvYWQgU3R1ZGlvIChkc3R1ZGlvLmV4ZSBpcyBhbiBhcmlhMi1iYXNlZCBkYWVtb24KZXhwb3NpbmcgSlNPTi1SUEMgb24g
MTI3LjAuMC4xOjxEbFBvcnQ+IHdpdGggImRzLioiIG1ldGhvZHMpLgoKV2hhdCBpdCBkb2VzCi0tLS0tLS0tLS0tLQoxLiBSZWxp
YWJpbGl0eSBwcm9maWxlICAtIGZpeGVzIHRoZSAiZ29lcyBvZmZsaW5lIiBidWc6IHRoZSBkYWVtb24gc2hpcHMgd2l0aAogICBt
YXgtdHJpZXM9NSAvIHJldHJ5LXdhaXQ9MCwgc28gYW55IFdpLUZpIGJsaXAsIEROUyBoaWNjdXAgb3IgTW9kZXJuLVN0YW5kYnkK
ICAgcmVzdW1lIGJ1cm5zIGFsbCByZXRyaWVzIGluIG1pbGxpc2Vjb25kcyBhbmQgZG93bmxvYWRzIGRpZSBpbiAiZXJyb3IiLgog
ICBXZSBzZXQgaW5maW5pdGUgcmV0cmllcyB3aXRoIGEgYmFjay1vZmYgYW5kIHNob3J0ZXIgY29ubmVjdCB0aW1lb3V0cy4KMi4g
TmV0d29yayB3YXRjaGRvZyAgICAgLSBkZXRlY3RzIG9mZmxpbmUvb25saW5lIHRyYW5zaXRpb25zLCByZS1xdWV1ZXMKICAgZG93
bmxvYWRzIHRoYXQgZGllZCBmcm9tIG5ldHdvcmsgZXJyb3JzLCBmb3JjZXMgdG9ycmVudHMgd2l0aCAwIHBlZXJzIHRvCiAgIHJl
LWFubm91bmNlIGFmdGVyIHJlY29ubmVjdCwgYW5kIGtlZXBzIHRoZSBQQyBmcm9tIGlkbGUtc2xlZXBpbmcgKHdoaWNoCiAgIGRy
b3BzIFdpLUZpKSB3aGlsZSBkb3dubG9hZHMgYXJlIHJ1bm5pbmcuCjMuIFNtYXJ0IGJhbmR3aWR0aCBtYW5hZ2VyIC0gZG93bmxv
YWRzIGF0IDEwMCUgd2hpbGUgeW91IGFyZSBub3QgdXNpbmcgdGhlCiAgIG5ldHdvcmsgeW91cnNlbGY7IHRoZSBtb21lbnQgeW91
IGJyb3dzZSAvIHN0cmVhbSAvIGNoYXQgaXQgeWllbGRzLCB1c2luZyBhCiAgIGxhdGVuY3ktZHJpdmVuIChidWZmZXJibG9hdCkg
QUlNRCBjb250cm9sbGVyIHNvIHBhZ2VzIHN0YXkgc25hcHB5LCB0aGVuCiAgIHJldHVybnMgdG8gZnVsbCBzcGVlZCBzaG9ydGx5
IGFmdGVyIHlvdSBzdG9wLgo0LiBUcmFja2VyIG9wdGltaXplciAgICAtIGtlZXBzIGEgZnJlc2ggdHJhY2tlciBsaXN0IChuZXdU
cmFja29uICsgbmdvc2FuZyksCiAgIHN5bmNzIGl0IGludG8gdHJhY2tlci5kYiwgd3JpdGVzIHRyYWNrZXJzLnR4dCBhbmQgZ2Vu
dGx5IGFjY2VsZXJhdGVzIHN0YWxsZWQKICAgdG9ycmVudHMgKG9uY2UgcGVyIHRhc2ssIHdpdGggY29vbGRvd25zIC0gdjEgcmVz
dGFydGVkIHRoZW0gZXZlcnkgNSBzKS4KCkNMSTogIHB5dGhvbncgdHJhY2tlcl9vcHRpbWl6ZXIucHkgICAgICAgICAgICBydW4g
aW4gYmFja2dyb3VuZAogICAgICBweXRob24gIHRyYWNrZXJfb3B0aW1pemVyLnB5IC0tcmVzdG9yZSAgcmVzdG9yZSBzcGVlZCBs
aW1pdHMgYW5kIGV4aXQKICAgICAgcHl0aG9uICB0cmFja2VyX29wdGltaXplci5weSAtLXN0YXR1cyAgIHByaW50IGN1cnJlbnQg
c3RhdGUgYW5kIGV4aXQKIiIiCgppbXBvcnQgb3MKaW1wb3J0IHN5cwppbXBvcnQganNvbgppbXBvcnQgdGltZQppbXBvcnQgc29j
a2V0CmltcG9ydCBzdHJ1Y3QKaW1wb3J0IHJhbmRvbQppbXBvcnQgc3FsaXRlMwppbXBvcnQgc3NsCmltcG9ydCBsb2dnaW5nCmlt
cG9ydCB0aHJlYWRpbmcKaW1wb3J0IGN0eXBlcwppbXBvcnQgdXJsbGliLmVycm9yCmltcG9ydCB1cmxsaWIucGFyc2UKaW1wb3J0
IHVybGxpYi5yZXF1ZXN0CmltcG9ydCB3aW5yZWcKZnJvbSBjdHlwZXMgaW1wb3J0IHdpbnR5cGVzCmZyb20gY29sbGVjdGlvbnMg
aW1wb3J0IGRlcXVlCmZyb20gY29uY3VycmVudC5mdXR1cmVzIGltcG9ydCBUaHJlYWRQb29sRXhlY3V0b3IKZnJvbSBsb2dnaW5n
LmhhbmRsZXJzIGltcG9ydCBSb3RhdGluZ0ZpbGVIYW5kbGVyCgojIC0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0t
LS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tCiMgUGF0aHMKIyAtLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0t
LS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLQpBUFBfRElSID0gb3MucGF0aC5leHBhbmR2
YXJzKHInJUxPQ0FMQVBQREFUQSVcRG93bmxvYWQgU3R1ZGlvJykKREFUQV9ESVIgPSBvcy5wYXRoLmpvaW4oQVBQX0RJUiwgJ2Rh
dGEnKQpvcy5tYWtlZGlycyhEQVRBX0RJUiwgZXhpc3Rfb2s9VHJ1ZSkKTE9HX0ZJTEUgPSBvcy5wYXRoLmpvaW4oREFUQV9ESVIs
ICd0cmFja2VyX29wdGltaXplci5sb2cnKQpTVEFURV9GSUxFID0gb3MucGF0aC5qb2luKERBVEFfRElSLCAnY29tcGFuaW9uX3N0
YXRlLmpzb24nKQpEQl9QQVRIID0gb3MucGF0aC5qb2luKERBVEFfRElSLCAndHJhY2tlci5kYicpClNFU1NJT05fRklMRSA9IG9z
LnBhdGguam9pbihEQVRBX0RJUiwgJ3Nlc3Npb24uZGF0JykKU0VTU0lPTl9CQUsgPSBvcy5wYXRoLmpvaW4oREFUQV9ESVIsICdz
ZXNzaW9uLmRhdC5iYWsnKQpERVNLVE9QX0ZJTEUgPSBvcy5wYXRoLmV4cGFuZHZhcnMociclVVNFUlBST0ZJTEUlXERlc2t0b3Bc
dHJhY2tlcnMudHh0JykKUkVHX1NFVFRJTkdTID0gcidTb2Z0d2FyZVxEb3dubG9hZCBTdHVkaW9cU2V0dGluZ3MnCgojIC0tLS0t
LS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tCiMgVHVu
YWJsZXMKIyAtLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0t
LS0tLS0tLQpLQiwgTUIgPSAxMDI0LCAxMDI0ICogMTAyNAoKIyBBcHBsaWVkIGdsb2JhbGx5IChuZXcgdGFza3MpIGFuZCByZS1h
cHBsaWVkIHdoZW5ldmVyIHRoZSBkYWVtb24gcmVzdGFydHMuClJFTElBQklMSVRZX09QVElPTlMgPSB7CiAgICAnbWF4LXRyaWVz
JzogJzAnLCAgICAgICAgICAgICAgICAgIyBuZXZlciBnaXZlIHVwIGJlY2F1c2Ugb2YgYSBzaG9ydCBvdXRhZ2UKICAgICdyZXRy
eS13YWl0JzogJzUnLCAgICAgICAgICAgICAgICAjIC4uLmJ1dCBiYWNrIG9mZiBpbnN0ZWFkIG9mIGJ1c3ktZmFpbGluZwogICAg
J2Nvbm5lY3QtdGltZW91dCc6ICcxNScsICAgICAgICAgICMgd2FzIDYwOiByZWNvdmVyIGZyb20gZGVhZCBzb2NrZXRzIGZhc3Rl
cgogICAgJ3RpbWVvdXQnOiAnMzAnLCAgICAgICAgICAgICAgICAgICMgd2FzIDYwCiAgICAnbWF4LWNvbm5lY3Rpb24tcGVyLXNl
cnZlcic6ICcxNicsICAjIHdhcyAxMDA6IHByZXZlbnRzIDQyOSBiYW5zICYgc2VsZWN0KCkgRkQgZXhoYXVzdGlvbgogICAgJ3Nw
bGl0JzogJzE2JywgICAgICAgICAgICAgICAgICAgICMgd2FzIDIwOiBtYXRjaGVzIG1heC1jb25uZWN0aW9uLXBlci1zZXJ2ZXIK
ICAgICdidC1tYXgtb3Blbi1maWxlcyc6ICcxMDAnLCAgICAgICAjIHdhcyAyNTA6IGxvd2VycyBoYW5kbGUvRkQgcHJlc3N1cmUg
b24gbG9uZyBzZXNzaW9ucwogICAgJ2J0LW1heC1wZWVycyc6ICcxNTAnLCAgICAgICAgICAgICMgc2FmZSB1bmRlciBXaW5kb3dz
IHNlbGVjdCgpIEZEX1NFVFNJWkUgd2l0aCAyIHRhc2tzCiAgICAnYnQtcmVxdWVzdC1wZWVyLXNwZWVkLWxpbWl0JzogJzEwTScs
ICAjIGxvb2sgZm9yIG1vcmUgcGVlcnMgdW50aWwgMTAgTUIvcwogICAgJ2J0LXRyYWNrZXItY29ubmVjdC10aW1lb3V0JzogJzEw
JywKICAgICdidC10cmFja2VyLXRpbWVvdXQnOiAnMTUnLAp9CiMgT3B0aW9ucyBhcmlhMiBjYW4gY2hhbmdlIG9uIGFuICphY3Rp
dmUqIGRvd25sb2FkIHdpdGhvdXQgcmVzdGFydGluZyBpdC4KTElWRV9UQVNLX09QVElPTlMgPSB7J2J0LW1heC1wZWVycyc6ICcx
NTAnLCAnYnQtcmVxdWVzdC1wZWVyLXNwZWVkLWxpbWl0JzogJzEwTSd9CgojIEJhbmR3aWR0aCBtYW5hZ2VyClVTRVJfSURMRV9T
ID0gOTAgICAgICAgICAgICAjIG5vIGtleWJvYXJkL21vdXNlIGZvciB0aGlzIGxvbmcgLT4gdXNlciBhd2F5CllJRUxEX0hPTERf
UyA9IDIwICAgICAgICAgICAjIHN0YXkgcG9saXRlIHRoaXMgbG9uZyBhZnRlciB0aGUgbGFzdCB1c2VyIGFjdGl2aXR5Ck9USEVS
X1RSQUZGSUNfTUlOID0gMTIwICogS0IgICAgIyBub24tRG93bmxvYWQtU3R1ZGlvIHRyYWZmaWMgdGhhdCBjb3VudHMgYXMgInVz
ZSIKU1RSRUFNX1RSQUZGSUNfTUlOID0gMzAwICogS0IgICAjIHZpZGVvIHBsYXlpbmcgaW4gYSBicm93c2VyIHdpdGggbm8gaW5w
dXQKSEVBVllfT1RIRVJfVFJBRkZJQyA9IDE1MDAgKiBLQiAgIyBhbm90aGVyIGFwcCBjbGVhcmx5IGJ1c3kgd2hpbGUgdXNlciBp
cyBwcmVzZW50CkRMX0ZMT09SID0gMjU2ICogS0IgICAgICAgICAjIG5ldmVyIHRocm90dGxlIGRvd25sb2FkcyBiZWxvdyB0aGlz
ClVMX0ZMT09SID0gNjQgKiBLQgpCTE9BVF9ISUdIX01TID0gODAgICAgICAgICAgIyBhZGRlZCBsYXRlbmN5IHRoYXQgaHVydHMg
YnJvd3NpbmcKQkxPQVRfTE9XX01TID0gMzAKUlRUX1RBUkdFVFMgPSBbKCcxLjEuMS4xJywgNDQzKSwgKCc4LjguOC44JywgNDQz
KSwgKCc5LjkuOS45JywgNDQzKV0KCiMgQXBwcyB3aG9zZSBmb3JlZ3JvdW5kIHVzZSBtZWFucyAidGhlIHVzZXIgaXMgdXNpbmcg
dGhlIG5ldHdvcmsgbm93IgpJTlRFUkFDVElWRV9ORVRfQVBQUyA9IHsKICAgICdjaHJvbWUuZXhlJywgJ21zZWRnZS5leGUnLCAn
ZmlyZWZveC5leGUnLCAnb3BlcmEuZXhlJywgJ29wZXJhX2d4LmV4ZScsCiAgICAnYnJhdmUuZXhlJywgJ3ZpdmFsZGkuZXhlJywg
J2Jyb3dzZXIuZXhlJywgJ2FyYy5leGUnLCAnbGlicmV3b2xmLmV4ZScsCiAgICAnd2F0ZXJmb3guZXhlJywgJ2Zsb29ycC5leGUn
LCAnemVuLmV4ZScsICd0aG9yaXVtLmV4ZScsICdjaHJvbWl1bS5leGUnLAogICAgJ2lleHBsb3JlLmV4ZScsICdkaXNjb3JkLmV4
ZScsICd0ZWxlZ3JhbS5leGUnLCAnNjRncmFtLmV4ZScsICdheXVncmFtLmV4ZScsCiAgICAnem9vbS5leGUnLCAndGVhbXMuZXhl
JywgJ21zLXRlYW1zLmV4ZScsICdzbGFjay5leGUnLCAnc3BvdGlmeS5leGUnLAogICAgJ3doYXRzYXBwLmV4ZScsICdza3lwZS5l
eGUnLCAnc3RlYW13ZWJoZWxwZXIuZXhlJywgJ3ZsYy5leGUnLCAnbXB2LmV4ZScsCn0KCiMgTmV0d29yayByZWNvdmVyeQpSRUNP
VkVSQUJMRV9FUlJPUlMgPSB7JzEnLCAnMicsICc1JywgJzYnLCAnMTknLCAnMjInLCAnMjknfSAgIyBhcmlhMiBleGl0IGNvZGVz
Ck1BWF9SRUFERF9QRVJfSVRFTSA9IDMwClNUQUxMX0dSQUNFX1MgPSA0NQpTVEFMTF9DT09MRE9XTl9TID0gMTUgKiA2MApSRUFO
Tk9VTkNFX0NPT0xET1dOX1MgPSAxMCAqIDYwCgpUUkFDS0VSX1JFRlJFU0hfT0tfUyA9IDIgKiAzNjAwClRSQUNLRVJfUkVGUkVT
SF9GQUlMX1MgPSA1ICogNjAKClBST1RFQ1RFRF9QQVRURVJOUyA9IFsnZHN0dWQuaW8nLCAnZHN0dWRpby5hcHAnLCAnZG93bmxv
YWRzdHVkaW8nLCAnMTI3LjAuMC4xOjY5NjknXQpUUkFDS0VSX1NPVVJDRVMgPSBbCiAgICAnaHR0cHM6Ly9uZXd0cmFja29uLmNv
bS9hcGkvc3RhYmxlJywKICAgICdodHRwczovL25ld3RyYWNrb24uY29tL2FwaS9saXZlJywKICAgICdodHRwczovL3Jhdy5naXRo
dWJ1c2VyY29udGVudC5jb20vbmdvc2FuZy90cmFja2Vyc2xpc3QvbWFzdGVyL3RyYWNrZXJzX2Jlc3QudHh0JywKXQpDT1JFX1RS
QUNLRVJTID0gWwogICAgInVkcDovL3RyYWNrZXIub3BlbnRyYWNrci5vcmc6MTMzNy9hbm5vdW5jZSIsCiAgICAidWRwOi8vb3Bl
bi5zdGVhbHRoLnNpOjgwL2Fubm91bmNlIiwKICAgICJ1ZHA6Ly90cmFja2VyLnRvcnJlbnQuZXUub3JnOjQ1MS9hbm5vdW5jZSIs
CiAgICAidWRwOi8vZXhwbG9kaWUub3JnOjY5NjkvYW5ub3VuY2UiLAogICAgInVkcDovL3RyYWNrZXIub3BlbmJpdHRvcnJlbnQu
Y29tOjY5NjkvYW5ub3VuY2UiLAogICAgInVkcDovL3RyYWNrZXIuZGxlci5vcmc6Njk2OS9hbm5vdW5jZSIsCiAgICAidWRwOi8v
dHJhY2tlci5iaXRzZWFyY2gudG86MTMzNy9hbm5vdW5jZSIsCiAgICAidWRwOi8vdHJhY2tlci50aW55LXZwcy5jb206Njk2OS9h
bm5vdW5jZSIsCiAgICAidWRwOi8vcDRwLmFyZW5hYmcuY29tOjEzMzcvYW5ub3VuY2UiLAogICAgInVkcDovL3RyYWNrZXIuY3lw
aGVycHVua3MucnU6Njk2OS9hbm5vdW5jZSIsCiAgICAiaHR0cDovL3A0cC5hcmVuYWJnLmNvbToxMzM3L2Fubm91bmNlIiwKICAg
ICJodHRwOi8vdHJhY2tlci5jbnN5c3RlbS5jYy9hbm5vdW5jZXIucGhwIiwKICAgICJodHRwOi8vcmV0cmFja2VyLmxvY2FsL2Fu
bm91bmNlIiwKICAgICJodHRwOi8vcmV0cmFja2VyLnNldnN0YXIubmV0OjI3MTAvYW5ub3VuY2UiLAogICAgImh0dHA6Ly9ydC50
YWNlLnJ1OjgwL2Fubm91bmNlIiwKXQoKIyAtLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0t
LS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLQojIExvZ2dpbmcgKHJvdGF0aW5nIC0gdjEgZ3JldyBmb3JldmVyKQojIC0tLS0tLS0t
LS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tCmxvZyA9IGxv
Z2dpbmcuZ2V0TG9nZ2VyKCdjb21wYW5pb24nKQpsb2cuc2V0TGV2ZWwobG9nZ2luZy5JTkZPKQpfaCA9IFJvdGF0aW5nRmlsZUhh
bmRsZXIoTE9HX0ZJTEUsIG1heEJ5dGVzPTEgKiBNQiwgYmFja3VwQ291bnQ9MiwgZW5jb2Rpbmc9J3V0Zi04JykKX2guc2V0Rm9y
bWF0dGVyKGxvZ2dpbmcuRm9ybWF0dGVyKCclKGFzY3RpbWUpcyBbJShsZXZlbG5hbWUpc10gJShtZXNzYWdlKXMnLCAnJVktJW0t
JWQgJUg6JU06JVMnKSkKbG9nLmFkZEhhbmRsZXIoX2gpCgoKZGVmIGZtdF9yYXRlKGIpOgogICAgaWYgbm90IGI6CiAgICAgICAg
cmV0dXJuICd1bmxpbWl0ZWQnCiAgICByZXR1cm4gZid7YiAvIE1COi4yZn0gTUIvcycgaWYgYiA+PSBNQiBlbHNlIGYne2IgLyBL
QjouMGZ9IEtCL3MnCgoKZGVmIGZtdF9zcGVlZChiKToKICAgIHJldHVybiBmJ3tiIC8gTUI6LjJmfSBNQi9zJyBpZiBiID49IE1C
IGVsc2UgZid7YiAvIEtCOi4wZn0gS0IvcycKCgpkZWYgcGFyc2Vfc2l6ZSh2KToKICAgICIiIicxME0nIC8gJzEwMjQwMCcgLyAn
NUsnIC0+IGludCBieXRlcy4iIiIKICAgIHMgPSBzdHIodikuc3RyaXAoKS51cHBlcigpCiAgICBtdWx0ID0gMQogICAgaWYgcy5l
bmRzd2l0aCgnSycpOgogICAgICAgIG11bHQsIHMgPSBLQiwgc1s6LTFdCiAgICBlbGlmIHMuZW5kc3dpdGgoJ00nKToKICAgICAg
ICBtdWx0LCBzID0gTUIsIHNbOi0xXQogICAgdHJ5OgogICAgICAgIHJldHVybiBpbnQoZmxvYXQocykgKiBtdWx0KQogICAgZXhj
ZXB0IFZhbHVlRXJyb3I6CiAgICAgICAgcmV0dXJuIE5vbmUKCgpkZWYgaXNfZGVmYXVsdF9kc190cmFja2VyKHVybCk6CiAgICB1
ID0gdXJsLmxvd2VyKCkKICAgIHJldHVybiBhbnkocCBpbiB1IGZvciBwIGluIFBST1RFQ1RFRF9QQVRURVJOUykKCgojIC0tLS0t
LS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tCiMgV2lu
MzIgaGVscGVycwojIC0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0t
LS0tLS0tLS0tLS0tCmtlcm5lbDMyID0gY3R5cGVzLldpbkRMTCgna2VybmVsMzInLCB1c2VfbGFzdF9lcnJvcj1UcnVlKQp1c2Vy
MzIgPSBjdHlwZXMuV2luRExMKCd1c2VyMzInLCB1c2VfbGFzdF9lcnJvcj1UcnVlKQppcGhscGFwaSA9IGN0eXBlcy5XaW5ETEwo
J2lwaGxwYXBpJykKCmtlcm5lbDMyLk9wZW5Qcm9jZXNzLnJlc3R5cGUgPSB3aW50eXBlcy5IQU5ETEUKa2VybmVsMzIuT3BlblBy
b2Nlc3MuYXJndHlwZXMgPSBbd2ludHlwZXMuRFdPUkQsIHdpbnR5cGVzLkJPT0wsIHdpbnR5cGVzLkRXT1JEXQprZXJuZWwzMi5D
bG9zZUhhbmRsZS5hcmd0eXBlcyA9IFt3aW50eXBlcy5IQU5ETEVdCmtlcm5lbDMyLlF1ZXJ5RnVsbFByb2Nlc3NJbWFnZU5hbWVX
LmFyZ3R5cGVzID0gW3dpbnR5cGVzLkhBTkRMRSwgd2ludHlwZXMuRFdPUkQsIHdpbnR5cGVzLkxQV1NUUiwKICAgICAgICAgICAg
ICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgY3R5cGVzLlBPSU5URVIod2ludHlwZXMuRFdPUkQpXQprZXJuZWwz
Mi5DcmVhdGVNdXRleFcucmVzdHlwZSA9IHdpbnR5cGVzLkhBTkRMRQprZXJuZWwzMi5HZXRUaWNrQ291bnQucmVzdHlwZSA9IHdp
bnR5cGVzLkRXT1JECmtlcm5lbDMyLlNldFRocmVhZEV4ZWN1dGlvblN0YXRlLnJlc3R5cGUgPSBjdHlwZXMuY191aW50MzIKa2Vy
bmVsMzIuU2V0VGhyZWFkRXhlY3V0aW9uU3RhdGUuYXJndHlwZXMgPSBbY3R5cGVzLmNfdWludDMyXQp1c2VyMzIuR2V0Rm9yZWdy
b3VuZFdpbmRvdy5yZXN0eXBlID0gd2ludHlwZXMuSFdORAp1c2VyMzIuR2V0V2luZG93VGhyZWFkUHJvY2Vzc0lkLmFyZ3R5cGVz
ID0gW3dpbnR5cGVzLkhXTkQsIGN0eXBlcy5QT0lOVEVSKHdpbnR5cGVzLkRXT1JEKV0KCkVTX0NPTlRJTlVPVVMgPSAweDgwMDAw
MDAwCkVTX1NZU1RFTV9SRVFVSVJFRCA9IDB4MDAwMDAwMDEKCgpjbGFzcyBMQVNUSU5QVVRJTkZPKGN0eXBlcy5TdHJ1Y3R1cmUp
OgogICAgX2ZpZWxkc18gPSBbKCdjYlNpemUnLCB3aW50eXBlcy5VSU5UKSwgKCdkd1RpbWUnLCB3aW50eXBlcy5EV09SRCldCgoK
Y2xhc3MgTUlCX0lGUk9XKGN0eXBlcy5TdHJ1Y3R1cmUpOgogICAgX2ZpZWxkc18gPSBbCiAgICAgICAgKCd3c3pOYW1lJywgY3R5
cGVzLmNfd2NoYXIgKiAyNTYpLCAoJ2R3SW5kZXgnLCB3aW50eXBlcy5EV09SRCksCiAgICAgICAgKCdkd1R5cGUnLCB3aW50eXBl
cy5EV09SRCksICgnZHdNdHUnLCB3aW50eXBlcy5EV09SRCksICgnZHdTcGVlZCcsIHdpbnR5cGVzLkRXT1JEKSwKICAgICAgICAo
J2R3UGh5c0FkZHJMZW4nLCB3aW50eXBlcy5EV09SRCksICgnYlBoeXNBZGRyJywgY3R5cGVzLmNfdWJ5dGUgKiA4KSwKICAgICAg
ICAoJ2R3QWRtaW5TdGF0dXMnLCB3aW50eXBlcy5EV09SRCksICgnZHdPcGVyU3RhdHVzJywgd2ludHlwZXMuRFdPUkQpLAogICAg
ICAgICgnZHdMYXN0Q2hhbmdlJywgd2ludHlwZXMuRFdPUkQpLCAoJ2R3SW5PY3RldHMnLCB3aW50eXBlcy5EV09SRCksCiAgICAg
ICAgKCdkd0luVWNhc3RQa3RzJywgd2ludHlwZXMuRFdPUkQpLCAoJ2R3SW5OVWNhc3RQa3RzJywgd2ludHlwZXMuRFdPUkQpLAog
ICAgICAgICgnZHdJbkRpc2NhcmRzJywgd2ludHlwZXMuRFdPUkQpLCAoJ2R3SW5FcnJvcnMnLCB3aW50eXBlcy5EV09SRCksCiAg
ICAgICAgKCdkd0luVW5rbm93blByb3RvcycsIHdpbnR5cGVzLkRXT1JEKSwgKCdkd091dE9jdGV0cycsIHdpbnR5cGVzLkRXT1JE
KSwKICAgICAgICAoJ2R3T3V0VWNhc3RQa3RzJywgd2ludHlwZXMuRFdPUkQpLCAoJ2R3T3V0TlVjYXN0UGt0cycsIHdpbnR5cGVz
LkRXT1JEKSwKICAgICAgICAoJ2R3T3V0RGlzY2FyZHMnLCB3aW50eXBlcy5EV09SRCksICgnZHdPdXRFcnJvcnMnLCB3aW50eXBl
cy5EV09SRCksCiAgICAgICAgKCdkd091dFFMZW4nLCB3aW50eXBlcy5EV09SRCksICgnZHdEZXNjckxlbicsIHdpbnR5cGVzLkRX
T1JEKSwKICAgICAgICAoJ2JEZXNjcicsIGN0eXBlcy5jX3VieXRlICogMjU2KSwKICAgIF0KCgpkZWYgdXNlcl9pZGxlX3NlY29u
ZHMoKToKICAgIGxpaSA9IExBU1RJTlBVVElORk8oY3R5cGVzLnNpemVvZihMQVNUSU5QVVRJTkZPKSwgMCkKICAgIGlmIG5vdCB1
c2VyMzIuR2V0TGFzdElucHV0SW5mbyhjdHlwZXMuYnlyZWYobGlpKSk6CiAgICAgICAgcmV0dXJuIDAuMAogICAgcmV0dXJuICgo
a2VybmVsMzIuR2V0VGlja0NvdW50KCkgLSBsaWkuZHdUaW1lKSAmIDB4RkZGRkZGRkYpIC8gMTAwMC4wCgoKZGVmIGZvcmVncm91
bmRfcHJvY2Vzc19uYW1lKCk6CiAgICB0cnk6CiAgICAgICAgaHduZCA9IHVzZXIzMi5HZXRGb3JlZ3JvdW5kV2luZG93KCkKICAg
ICAgICBpZiBub3QgaHduZDoKICAgICAgICAgICAgcmV0dXJuICcnCiAgICAgICAgcGlkID0gd2ludHlwZXMuRFdPUkQoKQogICAg
ICAgIHVzZXIzMi5HZXRXaW5kb3dUaHJlYWRQcm9jZXNzSWQoaHduZCwgY3R5cGVzLmJ5cmVmKHBpZCkpCiAgICAgICAgaCA9IGtl
cm5lbDMyLk9wZW5Qcm9jZXNzKDB4MTAwMCwgRmFsc2UsIHBpZC52YWx1ZSkgICMgUVVFUllfTElNSVRFRF9JTkZPUk1BVElPTgog
ICAgICAgIGlmIG5vdCBoOgogICAgICAgICAgICByZXR1cm4gJycKICAgICAgICB0cnk6CiAgICAgICAgICAgIGJ1ZiA9IGN0eXBl
cy5jcmVhdGVfdW5pY29kZV9idWZmZXIoMTAyNCkKICAgICAgICAgICAgc2l6ZSA9IHdpbnR5cGVzLkRXT1JEKDEwMjQpCiAgICAg
ICAgICAgIGlmIGtlcm5lbDMyLlF1ZXJ5RnVsbFByb2Nlc3NJbWFnZU5hbWVXKGgsIDAsIGJ1ZiwgY3R5cGVzLmJ5cmVmKHNpemUp
KToKICAgICAgICAgICAgICAgIHJldHVybiBvcy5wYXRoLmJhc2VuYW1lKGJ1Zi52YWx1ZSkubG93ZXIoKQogICAgICAgIGZpbmFs
bHk6CiAgICAgICAgICAgIGtlcm5lbDMyLkNsb3NlSGFuZGxlKGgpCiAgICBleGNlcHQgRXhjZXB0aW9uOgogICAgICAgIHBhc3MK
ICAgIHJldHVybiAnJwoKCmRlZiBzZXRfa2VlcF9hd2FrZShvbik6CiAgICBmbGFncyA9IEVTX0NPTlRJTlVPVVMgfCAoRVNfU1lT
VEVNX1JFUVVJUkVEIGlmIG9uIGVsc2UgMCkKICAgIGtlcm5lbDMyLlNldFRocmVhZEV4ZWN1dGlvblN0YXRlKGN0eXBlcy5jX3Vp
bnQzMihmbGFncykpCgoKY2xhc3MgTmljQ291bnRlcnM6CiAgICAiIiJCeXRlIGNvdW50ZXJzIG9mIHRoZSBpbnRlcmZhY2UgY2Fy
cnlpbmcgdGhlIGRlZmF1bHQgcm91dGUgKFdpLUZpKS4iIiIKCiAgICBkZWYgX19pbml0X18oc2VsZik6CiAgICAgICAgc2VsZi5w
cmV2ID0gTm9uZQogICAgICAgIHNlbGYuaWR4ID0gTm9uZQogICAgICAgIHNlbGYuaWR4X2NoZWNrZWQgPSAwCgogICAgZGVmIF9i
ZXN0X2luZGV4KHNlbGYpOgogICAgICAgIGRlc3QgPSBzdHJ1Y3QudW5wYWNrKCc8SScsIHNvY2tldC5pbmV0X2F0b24oJzEuMS4x
LjEnKSlbMF0KICAgICAgICBpZHggPSB3aW50eXBlcy5EV09SRCgpCiAgICAgICAgaWYgaXBobHBhcGkuR2V0QmVzdEludGVyZmFj
ZSh3aW50eXBlcy5EV09SRChkZXN0KSwgY3R5cGVzLmJ5cmVmKGlkeCkpID09IDA6CiAgICAgICAgICAgIHJldHVybiBpZHgudmFs
dWUKICAgICAgICByZXR1cm4gTm9uZQoKICAgIGRlZiBzYW1wbGUoc2VsZiwgbm93KToKICAgICAgICAiIiJSZXR1cm5zIChyeF9C
cHMsIHR4X0Jwcykgb3IgKE5vbmUsIE5vbmUpLiIiIgogICAgICAgIGlmIHNlbGYuaWR4IGlzIE5vbmUgb3Igbm93IC0gc2VsZi5p
ZHhfY2hlY2tlZCA+IDMwOgogICAgICAgICAgICBuZXdfaWR4ID0gc2VsZi5fYmVzdF9pbmRleCgpCiAgICAgICAgICAgIHNlbGYu
aWR4X2NoZWNrZWQgPSBub3cKICAgICAgICAgICAgaWYgbmV3X2lkeCAhPSBzZWxmLmlkeDoKICAgICAgICAgICAgICAgIHNlbGYu
aWR4LCBzZWxmLnByZXYgPSBuZXdfaWR4LCBOb25lCiAgICAgICAgaWYgc2VsZi5pZHggaXMgTm9uZToKICAgICAgICAgICAgcmV0
dXJuIE5vbmUsIE5vbmUKICAgICAgICByb3cgPSBNSUJfSUZST1coKQogICAgICAgIHJvdy5kd0luZGV4ID0gc2VsZi5pZHgKICAg
ICAgICBpZiBpcGhscGFwaS5HZXRJZkVudHJ5KGN0eXBlcy5ieXJlZihyb3cpKSAhPSAwOgogICAgICAgICAgICBzZWxmLmlkeCwg
c2VsZi5wcmV2ID0gTm9uZSwgTm9uZQogICAgICAgICAgICByZXR1cm4gTm9uZSwgTm9uZQogICAgICAgIGN1ciA9IChub3csIHJv
dy5kd0luT2N0ZXRzLCByb3cuZHdPdXRPY3RldHMpCiAgICAgICAgcHJldiwgc2VsZi5wcmV2ID0gc2VsZi5wcmV2LCBjdXIKICAg
ICAgICBpZiBub3QgcHJldiBvciBjdXJbMF0gLSBwcmV2WzBdIDw9IDAuMDU6CiAgICAgICAgICAgIHJldHVybiBOb25lLCBOb25l
CiAgICAgICAgZHQgPSBjdXJbMF0gLSBwcmV2WzBdCiAgICAgICAgcnggPSAoKGN1clsxXSAtIHByZXZbMV0pICYgMHhGRkZGRkZG
RikgLyBkdAogICAgICAgIHR4ID0gKChjdXJbMl0gLSBwcmV2WzJdKSAmIDB4RkZGRkZGRkYpIC8gZHQKICAgICAgICByZXR1cm4g
cngsIHR4CgoKIyAtLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0t
LS0tLS0tLS0tLQojIExhdGVuY3kgLyBjb25uZWN0aXZpdHkgcHJvYmUgKGJhY2tncm91bmQgdGhyZWFkKQojIC0tLS0tLS0tLS0t
LS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tCmNsYXNzIE5ldFBy
b2JlKHRocmVhZGluZy5UaHJlYWQpOgogICAgZGVmIF9faW5pdF9fKHNlbGYpOgogICAgICAgIHN1cGVyKCkuX19pbml0X18oZGFl
bW9uPVRydWUsIG5hbWU9J25ldHByb2JlJykKICAgICAgICBzZWxmLmxvY2sgPSB0aHJlYWRpbmcuTG9jaygpCiAgICAgICAgc2Vs
Zi5yZXN1bHRzID0gZGVxdWUobWF4bGVuPTE1MCkgICAjICh0aW1lLCBydHRfbXMgb3IgTm9uZSkgfjUgbWluCiAgICAgICAgc2Vs
Zi5sYXRlc3RfcnR0ID0gTm9uZQogICAgICAgIHNlbGYub25saW5lID0gVHJ1ZQogICAgICAgIHNlbGYuaW50ZXJ2YWwgPSAyLjAg
ICAgICAgICAgICAgICAgIyBzbG93ZWQgdG8gMTVzIHdoaWxlIGlkbGUKCiAgICBkZWYgcmVzZXQoc2VsZik6CiAgICAgICAgd2l0
aCBzZWxmLmxvY2s6CiAgICAgICAgICAgIHNlbGYucmVzdWx0cy5jbGVhcigpCiAgICAgICAgICAgIHNlbGYubGF0ZXN0X3J0dCA9
IE5vbmUKCiAgICBkZWYgcnVuKHNlbGYpOgogICAgICAgIGlkeCA9IDAgICAjIHN0aWNrIHRvIHRoZSBsYXN0IHRhcmdldCB0aGF0
IGFuc3dlcmVkOyByb3RhdGUgb24gZmFpbHVyZQogICAgICAgIHdoaWxlIFRydWU6CiAgICAgICAgICAgIGhvc3QsIHBvcnQgPSBS
VFRfVEFSR0VUU1tpZHhdCiAgICAgICAgICAgIHQwID0gdGltZS5wZXJmX2NvdW50ZXIoKQogICAgICAgICAgICBydHQgPSBOb25l
CiAgICAgICAgICAgIHRyeToKICAgICAgICAgICAgICAgIHdpdGggc29ja2V0LmNyZWF0ZV9jb25uZWN0aW9uKChob3N0LCBwb3J0
KSwgdGltZW91dD0yLjApOgogICAgICAgICAgICAgICAgICAgIHJ0dCA9ICh0aW1lLnBlcmZfY291bnRlcigpIC0gdDApICogMTAw
MC4wCiAgICAgICAgICAgIGV4Y2VwdCBPU0Vycm9yOgogICAgICAgICAgICAgICAgaWR4ID0gKGlkeCArIDEpICUgbGVuKFJUVF9U
QVJHRVRTKQogICAgICAgICAgICB3aXRoIHNlbGYubG9jazoKICAgICAgICAgICAgICAgIGlmIHJ0dCBpcyBub3QgTm9uZSBhbmQg
Z2V0YXR0cihzZWxmLCAnX2xhc3RfdGFyZ2V0JywgaWR4KSAhPSBpZHg6CiAgICAgICAgICAgICAgICAgICAgc2VsZi5yZXN1bHRz
ID0gZGVxdWUoWyh0LCBOb25lKSBmb3IgdCwgXyBpbiBzZWxmLnJlc3VsdHNdLCBtYXhsZW49MTUwKSAgIyBuZXcgYmFzZWxpbmUK
ICAgICAgICAgICAgICAgIGlmIHJ0dCBpcyBub3QgTm9uZToKICAgICAgICAgICAgICAgICAgICBzZWxmLl9sYXN0X3RhcmdldCA9
IGlkeAogICAgICAgICAgICAgICAgc2VsZi5yZXN1bHRzLmFwcGVuZCgodGltZS50aW1lKCksIHJ0dCkpCiAgICAgICAgICAgICAg
ICBzZWxmLmxhdGVzdF9ydHQgPSBydHQKICAgICAgICAgICAgICAgIHJlY2VudCA9IFtyIGZvciBfLCByIGluIGxpc3Qoc2VsZi5y
ZXN1bHRzKVstMzpdXQogICAgICAgICAgICAgICAgc2VsZi5vbmxpbmUgPSBhbnkociBpcyBub3QgTm9uZSBmb3IgciBpbiByZWNl
bnQpCiAgICAgICAgICAgIHRpbWUuc2xlZXAoc2VsZi5pbnRlcnZhbCBpZiBzZWxmLm9ubGluZSBlbHNlIDIuMCkKCiAgICBkZWYg
c25hcHNob3Qoc2VsZik6CiAgICAgICAgd2l0aCBzZWxmLmxvY2s6CiAgICAgICAgICAgIGdvb2QgPSBbciBmb3IgXywgciBpbiBz
ZWxmLnJlc3VsdHMgaWYgciBpcyBub3QgTm9uZV0KICAgICAgICAgICAgYmFzZSA9IG1pbihnb29kKSBpZiBnb29kIGVsc2UgTm9u
ZQogICAgICAgICAgICByZXR1cm4gc2VsZi5vbmxpbmUsIHNlbGYubGF0ZXN0X3J0dCwgYmFzZQoKCiMgLS0tLS0tLS0tLS0tLS0t
LS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0KIyBCYW5kd2lkdGggY29u
dHJvbGxlciAocHVyZSBsb2dpYyAtPiB1bml0LXRlc3RhYmxlKQojIC0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0t
LS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tCmNsYXNzIEJhbmR3aWR0aENvbnRyb2xsZXI6CiAgICBkZWYg
X19pbml0X18oc2VsZik6CiAgICAgICAgc2VsZi5jYXBfZXN0ID0gMiAqIE1CICAgICAgICAjIGRvd25saW5rIGNhcGFjaXR5IGVz
dGltYXRlIChwZWFrLCBkZWNheWluZykKICAgICAgICBzZWxmLnVwX2VzdCA9IDUxMiAqIEtCICAgICAgICMgdXBsaW5rIGNhcGFj
aXR5IGVzdGltYXRlCiAgICAgICAgc2VsZi5vdGhlcl9lbWEgPSAwLjAKICAgICAgICBzZWxmLm90aGVyX3N0cmVhayA9IDAKICAg
ICAgICBzZWxmLmxhc3Rfc2lnbmFsID0gLTFlOQogICAgICAgIHNlbGYubW9kZSA9ICdGVUxMJwogICAgICAgIHNlbGYubGltaXQg
PSAwCiAgICAgICAgc2VsZi5sYXN0X2FpbWQgPSAwLjAKICAgICAgICBzZWxmLnJlYXNvbiA9ICcnCgogICAgZGVmIHVwZGF0ZShz
ZWxmLCBub3csIG5pY19yeCwgbmljX3R4LCBkc19kbCwgZHNfdWwsIGlkbGVfcywgZmdfYXBwLCBydHQsIGJhc2VfcnR0KToKICAg
ICAgICAiIiJSZXR1cm5zIChkb3dubG9hZF9saW1pdF9ieXRlcyBvciAwIGZvciB1bmxpbWl0ZWQsIHlpZWxkX3VwbG9hZDogYm9v
bCkuIiIiCiAgICAgICAgb2JzZXJ2ZWRfcnggPSBuaWNfcnggaWYgbmljX3J4IGlzIG5vdCBOb25lIGVsc2UgZHNfZGwKICAgICAg
ICBvYnNlcnZlZF90eCA9IG5pY190eCBpZiBuaWNfdHggaXMgbm90IE5vbmUgZWxzZSBkc191bAogICAgICAgIHNlbGYuY2FwX2Vz
dCA9IG1heChzZWxmLmNhcF9lc3QgKiAwLjk5OTUsIG9ic2VydmVkX3J4LCAxICogTUIpCiAgICAgICAgc2VsZi51cF9lc3QgPSBt
YXgoc2VsZi51cF9lc3QgKiAwLjk5OTUsIG9ic2VydmVkX3R4LCAxMjggKiBLQikKCiAgICAgICAgaWYgbmljX3J4IGlzIG5vdCBO
b25lOgogICAgICAgICAgICBvdmVyaGVhZCA9IGRzX2RsICogMC4wNiArIDIwICogS0IKICAgICAgICAgICAgb3RoZXIgPSBtYXgo
MC4wLCBuaWNfcnggLSBkc19kbCAtIG92ZXJoZWFkKQogICAgICAgIGVsc2U6CiAgICAgICAgICAgIG90aGVyID0gMC4wCiAgICAg
ICAgc2VsZi5vdGhlcl9lbWEgPSAwLjggKiBzZWxmLm90aGVyX2VtYSArIDAuMiAqIG90aGVyCiAgICAgICAgIyBhcmlhMidzIHNw
ZWVkIGlzIGEgc21vb3RoZWQgYXZlcmFnZSB3aGlsZSBOSUMgY291bnRlcnMgYXJlIGluc3RhbnRhbmVvdXMsCiAgICAgICAgIyBz
byBkZW1hbmQgYSBjbGVhciwgc3VzdGFpbmVkIHN1cnBsdXMgYmVmb3JlIGNhbGxpbmcgaXQgInNvbWVvbmUgZWxzZSIuCiAgICAg
ICAgb3RoZXJfdGhyID0gbWF4KE9USEVSX1RSQUZGSUNfTUlOLCAwLjE1ICogZHNfZGwpCiAgICAgICAgc2VsZi5vdGhlcl9zdHJl
YWsgPSBzZWxmLm90aGVyX3N0cmVhayArIDEgaWYgc2VsZi5vdGhlcl9lbWEgPiBtYXgoSEVBVllfT1RIRVJfVFJBRkZJQywgb3Ro
ZXJfdGhyKSBlbHNlIDAKCiAgICAgICAgcHJlc2VudCA9IGlkbGVfcyA8IFVTRVJfSURMRV9TCiAgICAgICAgbmV0X2FwcCA9IGZn
X2FwcCBpbiBJTlRFUkFDVElWRV9ORVRfQVBQUwogICAgICAgIHNpZ25hbCwgd2h5ID0gRmFsc2UsICcnCiAgICAgICAgaWYgcHJl
c2VudCBhbmQgbmV0X2FwcDoKICAgICAgICAgICAgc2lnbmFsLCB3aHkgPSBUcnVlLCBmJ3VzaW5nIHtmZ19hcHB9JwogICAgICAg
IGVsaWYgbmV0X2FwcCBhbmQgc2VsZi5vdGhlcl9lbWEgPiBtYXgoU1RSRUFNX1RSQUZGSUNfTUlOLCAwLjA4ICogZHNfZGwpOgog
ICAgICAgICAgICBzaWduYWwsIHdoeSA9IFRydWUsIGYnc3RyZWFtaW5nIGluIHtmZ19hcHB9JwogICAgICAgIGVsaWYgcHJlc2Vu
dCBhbmQgc2VsZi5vdGhlcl9zdHJlYWsgPj0gNToKICAgICAgICAgICAgc2lnbmFsLCB3aHkgPSBUcnVlLCBmJ290aGVyIHRyYWZm
aWMge2ZtdF9yYXRlKHNlbGYub3RoZXJfZW1hKX0nCiAgICAgICAgaWYgc2lnbmFsOgogICAgICAgICAgICBzZWxmLmxhc3Rfc2ln
bmFsID0gbm93CiAgICAgICAgICAgIHNlbGYucmVhc29uID0gd2h5CgogICAgICAgIGlmIG5vdyAtIHNlbGYubGFzdF9zaWduYWwg
Pj0gWUlFTERfSE9MRF9TOgogICAgICAgICAgICBzZWxmLm1vZGUsIHNlbGYubGltaXQgPSAnRlVMTCcsIDAKICAgICAgICAgICAg
cmV0dXJuIDAsIEZhbHNlCgogICAgICAgIGlmIHNlbGYubW9kZSAhPSAnWUlFTEQnOgogICAgICAgICAgICBzZWxmLm1vZGUgPSAn
WUlFTEQnCiAgICAgICAgICAgIHNlbGYubGltaXQgPSBtYXgoRExfRkxPT1IsIHNlbGYuY2FwX2VzdCAqIDAuNiAtIHNlbGYub3Ro
ZXJfZW1hKQogICAgICAgICAgICBzZWxmLmxhc3RfYWltZCA9IG5vdwogICAgICAgICAgICByZXR1cm4gaW50KHNlbGYubGltaXQp
LCBUcnVlCgogICAgICAgIGlmIG5vdyAtIHNlbGYubGFzdF9haW1kID49IDIuMDoKICAgICAgICAgICAgc2VsZi5sYXN0X2FpbWQg
PSBub3cKICAgICAgICAgICAgYmxvYXQgPSAocnR0IC0gYmFzZV9ydHQpIGlmIChydHQgaXMgbm90IE5vbmUgYW5kIGJhc2VfcnR0
IGlzIG5vdCBOb25lKSBlbHNlIE5vbmUKICAgICAgICAgICAgaWYgYmxvYXQgaXMgbm90IE5vbmUgYW5kIGJsb2F0ID4gQkxPQVRf
SElHSF9NUzoKICAgICAgICAgICAgICAgIHNlbGYubGltaXQgKj0gMC43ICAgICAgICAgICAgICAgICAgICAgICAjIG11bHRpcGxp
Y2F0aXZlIGRlY3JlYXNlCiAgICAgICAgICAgIGVsaWYgYmxvYXQgaXMgTm9uZSBvciBibG9hdCA8IEJMT0FUX0xPV19NUzoKICAg
ICAgICAgICAgICAgIHNlbGYubGltaXQgKz0gc2VsZi5jYXBfZXN0ICogMC4wNCAgICAgICAjIGFkZGl0aXZlIGluY3JlYXNlCiAg
ICAgICAgY2VpbGluZyA9IG1heChETF9GTE9PUiwgc2VsZi5jYXBfZXN0ICogMC44NSAtIHNlbGYub3RoZXJfZW1hICogMS4yNSkK
ICAgICAgICBzZWxmLmxpbWl0ID0gbWluKG1heChzZWxmLmxpbWl0LCBETF9GTE9PUiksIGNlaWxpbmcpCiAgICAgICAgcmV0dXJu
IGludChzZWxmLmxpbWl0KSwgVHJ1ZQoKICAgIGRlZiB1cGxvYWRfY2FwKHNlbGYsIG9yaWdpbmFsKToKICAgICAgICBjYXAgPSBt
YXgoVUxfRkxPT1IsIGludChzZWxmLnVwX2VzdCAqIDAuNCkpCiAgICAgICAgcmV0dXJuIG1pbihjYXAsIG9yaWdpbmFsKSBpZiBv
cmlnaW5hbCBlbHNlIGNhcAoKCiMgLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0t
LS0tLS0tLS0tLS0tLS0tLS0tLS0KIyBEYWVtb24gUlBDCiMgLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0t
LS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0KY2xhc3MgUnBjRXJyb3IoRXhjZXB0aW9uKToKICAgIHBhc3MKCgpk
ZWYgcmVhZF9yZWdpc3RyeSgpOgogICAgb3V0ID0geydwb3J0JzogMTcwNjEsICd0b2tlbic6ICcnLCAnZG93bmxvYWRfZGlyJzog
Jyd9CiAgICB0cnk6CiAgICAgICAgd2l0aCB3aW5yZWcuT3BlbktleSh3aW5yZWcuSEtFWV9DVVJSRU5UX1VTRVIsIFJFR19TRVRU
SU5HUykgYXMga2V5OgogICAgICAgICAgICBmb3IgbmFtZSwgZmllbGQgaW4gKCgnRGxQb3J0JywgJ3BvcnQnKSwgKCdEbFRva2Vu
JywgJ3Rva2VuJyksICgnRG93bmxvYWRQYXRoJywgJ2Rvd25sb2FkX2RpcicpKToKICAgICAgICAgICAgICAgIHRyeToKICAgICAg
ICAgICAgICAgICAgICB2YWwsIF8gPSB3aW5yZWcuUXVlcnlWYWx1ZUV4KGtleSwgbmFtZSkKICAgICAgICAgICAgICAgIGV4Y2Vw
dCBPU0Vycm9yOgogICAgICAgICAgICAgICAgICAgIGNvbnRpbnVlCiAgICAgICAgICAgICAgICBpZiBmaWVsZCA9PSAncG9ydCc6
CiAgICAgICAgICAgICAgICAgICAgb3V0Wydwb3J0J10gPSBpbnQodmFsKQogICAgICAgICAgICAgICAgZWxpZiBmaWVsZCA9PSAn
dG9rZW4nOgogICAgICAgICAgICAgICAgICAgIHJhdyA9IHZhbC5kZWNvZGUoJ2xhdGluMScsIGVycm9ycz0naWdub3JlJykgaWYg
aXNpbnN0YW5jZSh2YWwsIGJ5dGVzKSBlbHNlIHN0cih2YWwpCiAgICAgICAgICAgICAgICAgICAgb3V0Wyd0b2tlbiddID0gcmF3
LnNwbGl0KCdAQnl0ZUFycmF5KCcpWzFdLnJzdHJpcCgnKScpIGlmICdAQnl0ZUFycmF5KCcgaW4gcmF3IGVsc2UgcmF3LnN0cmlw
KCkKICAgICAgICAgICAgICAgIGVsc2U6CiAgICAgICAgICAgICAgICAgICAgb3V0Wydkb3dubG9hZF9kaXInXSA9IHN0cih2YWwp
CiAgICBleGNlcHQgT1NFcnJvciBhcyBlOgogICAgICAgIGxvZy53YXJuaW5nKGYnQ291bGQgbm90IHJlYWQgcmVnaXN0cnkgc2V0
dGluZ3M6IHtlfScpCiAgICByZXR1cm4gb3V0CgoKY2xhc3MgRGFlbW9uOgogICAgZGVmIF9faW5pdF9fKHNlbGYpOgogICAgICAg
IHNlbGYucG9ydCwgc2VsZi50b2tlbiA9IDE3MDYxLCAnJwogICAgICAgIHNlbGYucmVmcmVzaCgpCgogICAgZGVmIHJlZnJlc2go
c2VsZik6CiAgICAgICAgciA9IHJlYWRfcmVnaXN0cnkoKQogICAgICAgIHNlbGYucG9ydCwgc2VsZi50b2tlbiA9IHJbJ3BvcnQn
XSwgclsndG9rZW4nXQoKICAgIGRlZiBjYWxsKHNlbGYsIG1ldGhvZCwgKnBhcmFtcywgdGltZW91dD00LjApOgogICAgICAgIHBh
eWxvYWQgPSB7J2pzb25ycGMnOiAnMi4wJywgJ2lkJzogJ2MyJywgJ21ldGhvZCc6IG1ldGhvZCwKICAgICAgICAgICAgICAgICAg
ICdwYXJhbXMnOiBbZid0b2tlbjp7c2VsZi50b2tlbn0nXSArIGxpc3QocGFyYW1zKX0KICAgICAgICByZXEgPSB1cmxsaWIucmVx
dWVzdC5SZXF1ZXN0KGYnaHR0cDovLzEyNy4wLjAuMTp7c2VsZi5wb3J0fS9qc29ucnBjJywKICAgICAgICAgICAgICAgICAgICAg
ICAgICAgICAgICAgICAgIGRhdGE9anNvbi5kdW1wcyhwYXlsb2FkKS5lbmNvZGUoJ3V0Zi04JyksCiAgICAgICAgICAgICAgICAg
ICAgICAgICAgICAgICAgICAgICBoZWFkZXJzPXsnQ29udGVudC1UeXBlJzogJ2FwcGxpY2F0aW9uL2pzb24nfSkKICAgICAgICB0
cnk6CiAgICAgICAgICAgIHdpdGggdXJsbGliLnJlcXVlc3QudXJsb3BlbihyZXEsIHRpbWVvdXQ9dGltZW91dCkgYXMgcmVzcDoK
ICAgICAgICAgICAgICAgIGRhdGEgPSBqc29uLmxvYWRzKHJlc3AucmVhZCgpLmRlY29kZSgndXRmLTgnKSkKICAgICAgICBleGNl
cHQgdXJsbGliLmVycm9yLkhUVFBFcnJvciBhcyBlOgogICAgICAgICAgICB0cnk6CiAgICAgICAgICAgICAgICBkYXRhID0ganNv
bi5sb2FkcyhlLnJlYWQoKS5kZWNvZGUoJ3V0Zi04JykpCiAgICAgICAgICAgIGV4Y2VwdCBFeGNlcHRpb246CiAgICAgICAgICAg
ICAgICByYWlzZSBScGNFcnJvcihmJ0hUVFAge2UuY29kZX0nKSBmcm9tIE5vbmUKICAgICAgICBpZiAnZXJyb3InIGluIGRhdGE6
CiAgICAgICAgICAgIHJhaXNlIFJwY0Vycm9yKGRhdGFbJ2Vycm9yJ10uZ2V0KCdtZXNzYWdlJywgc3RyKGRhdGFbJ2Vycm9yJ10p
KSkKICAgICAgICByZXR1cm4gZGF0YS5nZXQoJ3Jlc3VsdCcpCgoKIyAtLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0t
LS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLQojIFBlcnNpc3RlbnQgc3RhdGUgKHNvIGxpbWl0cyBjYW4g
YWx3YXlzIGJlIHJlc3RvcmVkKQojIC0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0t
LS0tLS0tLS0tLS0tLS0tLS0tLS0tCmRlZiBsb2FkX3N0YXRlKCk6CiAgICB0cnk6CiAgICAgICAgd2l0aCBvcGVuKFNUQVRFX0ZJ
TEUsICdyJywgZW5jb2Rpbmc9J3V0Zi04JykgYXMgZjoKICAgICAgICAgICAgcmV0dXJuIGpzb24ubG9hZChmKQogICAgZXhjZXB0
IEV4Y2VwdGlvbjoKICAgICAgICByZXR1cm4ge30KCgpkZWYgc2F2ZV9zdGF0ZShzdCk6CiAgICB0cnk6CiAgICAgICAgdG1wID0g
U1RBVEVfRklMRSArICcudG1wJwogICAgICAgIHdpdGggb3Blbih0bXAsICd3JywgZW5jb2Rpbmc9J3V0Zi04JykgYXMgZjoKICAg
ICAgICAgICAganNvbi5kdW1wKHN0LCBmLCBpbmRlbnQ9MSkKICAgICAgICBvcy5yZXBsYWNlKHRtcCwgU1RBVEVfRklMRSkKICAg
IGV4Y2VwdCBFeGNlcHRpb24gYXMgZToKICAgICAgICBsb2cud2FybmluZyhmJ0NvdWxkIG5vdCBzYXZlIHN0YXRlOiB7ZX0nKQoK
CiMgLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0t
LS0KIyBUcmFja2VycwojIC0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0t
LS0tLS0tLS0tLS0tLS0tCmRlZiBmZXRjaF9vbmxpbmVfdHJhY2tlcnMoKToKICAgICIiIlJldHVybnMgKG9yZGVyZWQgdHJhY2tl
ciBsaXN0LCBudW1iZXIgb2Ygc291cmNlcyB0aGF0IHN1Y2NlZWRlZCkuIiIiCiAgICBjdHggPSBzc2wuY3JlYXRlX2RlZmF1bHRf
Y29udGV4dCgpCiAgICBvcmRlcmVkLCBzZWVuLCBvayA9IFtdLCBzZXQoKSwgMAoKICAgIGRlZiBhZGQodCk6CiAgICAgICAgaWYg
dCBub3QgaW4gc2VlbjoKICAgICAgICAgICAgc2Vlbi5hZGQodCkKICAgICAgICAgICAgb3JkZXJlZC5hcHBlbmQodCkKCiAgICBm
b3IgdCBpbiBDT1JFX1RSQUNLRVJTOgogICAgICAgIGFkZCh0KQogICAgZm9yIHNyYyBpbiBUUkFDS0VSX1NPVVJDRVM6CiAgICAg
ICAgdHJ5OgogICAgICAgICAgICByZXEgPSB1cmxsaWIucmVxdWVzdC5SZXF1ZXN0KHNyYywgaGVhZGVycz17J1VzZXItQWdlbnQn
OiAnTW96aWxsYS81LjAgKFdpbmRvd3MgTlQgMTAuMDsgV2luNjQ7IHg2NCknfSkKICAgICAgICAgICAgdHJ5OgogICAgICAgICAg
ICAgICAgcmVzcCA9IHVybGxpYi5yZXF1ZXN0LnVybG9wZW4ocmVxLCBjb250ZXh0PWN0eCwgdGltZW91dD04LjApCiAgICAgICAg
ICAgIGV4Y2VwdCB1cmxsaWIuZXJyb3IuVVJMRXJyb3IgYXMgZToKICAgICAgICAgICAgICAgIGlmICdDRVJUSUZJQ0FURScgbm90
IGluIHN0cihlKS51cHBlcigpOgogICAgICAgICAgICAgICAgICAgIHJhaXNlCiAgICAgICAgICAgICAgICBpbnNlY3VyZSA9IHNz
bC5jcmVhdGVfZGVmYXVsdF9jb250ZXh0KCkKICAgICAgICAgICAgICAgIGluc2VjdXJlLmNoZWNrX2hvc3RuYW1lID0gRmFsc2UK
ICAgICAgICAgICAgICAgIGluc2VjdXJlLnZlcmlmeV9tb2RlID0gc3NsLkNFUlRfTk9ORQogICAgICAgICAgICAgICAgcmVzcCA9
IHVybGxpYi5yZXF1ZXN0LnVybG9wZW4ocmVxLCBjb250ZXh0PWluc2VjdXJlLCB0aW1lb3V0PTguMCkKICAgICAgICAgICAgd2l0
aCByZXNwOgogICAgICAgICAgICAgICAgZm9yIGxpbmUgaW4gcmVzcC5yZWFkKCkuZGVjb2RlKCd1dGYtOCcsIGVycm9ycz0naWdu
b3JlJykuc3BsaXRsaW5lcygpOgogICAgICAgICAgICAgICAgICAgIGxpbmUgPSBsaW5lLnN0cmlwKCkKICAgICAgICAgICAgICAg
ICAgICBpZiBsaW5lLnN0YXJ0c3dpdGgoKCdodHRwOi8vJywgJ2h0dHBzOi8vJywgJ3VkcDovLycpKToKICAgICAgICAgICAgICAg
ICAgICAgICAgYWRkKGxpbmUpCiAgICAgICAgICAgIG9rICs9IDEKICAgICAgICAgICAgbG9nLmluZm8oZidGZXRjaGVkIHRyYWNr
ZXJzIGZyb20ge3NyY30uIFBvb2wgc2l6ZToge2xlbihvcmRlcmVkKX0nKQogICAgICAgIGV4Y2VwdCBFeGNlcHRpb24gYXMgZToK
ICAgICAgICAgICAgbG9nLndhcm5pbmcoZidDb3VsZCBub3QgZmV0Y2ggZnJvbSB7c3JjfToge2V9JykKICAgIHJldHVybiBvcmRl
cmVkLCBvawoKCmRlZiBxdWVyeV91ZHBfdHJhY2tlcihob3N0LCBwb3J0LCBpbmZvX2hhc2hfaGV4LCBsaXN0ZW5fcG9ydCk6CiAg
ICAiIiJCRVAgMTUgYW5ub3VuY2U7IHJldHVybnMgbGlzdCBvZiAoaXAsIHBvcnQpLiIiIgogICAgdHJ5OgogICAgICAgIGFkZHIg
PSBzb2NrZXQuZ2V0YWRkcmluZm8oaG9zdCwgcG9ydCwgc29ja2V0LkFGX0lORVQsIHNvY2tldC5TT0NLX0RHUkFNKVswXVs0XQog
ICAgZXhjZXB0IE9TRXJyb3I6CiAgICAgICAgcmV0dXJuIFtdCiAgICBzb2NrID0gc29ja2V0LnNvY2tldChzb2NrZXQuQUZfSU5F
VCwgc29ja2V0LlNPQ0tfREdSQU0pCiAgICBzb2NrLnNldHRpbWVvdXQoMy4wKQogICAgdHJ5OgogICAgICAgIHRpZCA9IHJhbmRv
bS5nZXRyYW5kYml0cygzMSkKICAgICAgICBzb2NrLnNlbmR0byhzdHJ1Y3QucGFjaygnIVFJSScsIDB4NDE3MjcxMDE5ODAsIDAs
IHRpZCksIGFkZHIpCiAgICAgICAgcmVzcCA9IHNvY2sucmVjdigyMDQ4KQogICAgICAgIGlmIGxlbihyZXNwKSA8IDE2OgogICAg
ICAgICAgICByZXR1cm4gW10KICAgICAgICBhY3Rpb24sIHJ0aWQsIGNvbm5faWQgPSBzdHJ1Y3QudW5wYWNrKCchSUlRJywgcmVz
cFs6MTZdKQogICAgICAgIGlmIGFjdGlvbiAhPSAwIG9yIHJ0aWQgIT0gdGlkOgogICAgICAgICAgICByZXR1cm4gW10KICAgICAg
ICB0aWQyID0gcmFuZG9tLmdldHJhbmRiaXRzKDMxKQogICAgICAgIHBrdCA9IHN0cnVjdC5wYWNrKCchUUlJMjBzMjBzUVFRSUlJ
aUgnLCBjb25uX2lkLCAxLCB0aWQyLCBieXRlcy5mcm9taGV4KGluZm9faGFzaF9oZXgpLAogICAgICAgICAgICAgICAgICAgICAg
ICAgIGInLURTLTEyMjAtJyArIHJhbmRvbS5yYW5kYnl0ZXMoMTEpLCAwLCAxIDw8IDMwLCAwLCAwLCAwLAogICAgICAgICAgICAg
ICAgICAgICAgICAgIHJhbmRvbS5nZXRyYW5kYml0cygzMiksIDgwLCBsaXN0ZW5fcG9ydCkKICAgICAgICBzb2NrLnNlbmR0byhw
a3QsIGFkZHIpCiAgICAgICAgcmVzcCA9IHNvY2sucmVjdig0MDk2KQogICAgICAgIGlmIGxlbihyZXNwKSA8IDIwOgogICAgICAg
ICAgICByZXR1cm4gW10KICAgICAgICBhY3Rpb24sIHJ0aWQgPSBzdHJ1Y3QudW5wYWNrKCchSUknLCByZXNwWzo4XSkKICAgICAg
ICBpZiBhY3Rpb24gIT0gMSBvciBydGlkICE9IHRpZDI6CiAgICAgICAgICAgIHJldHVybiBbXQogICAgICAgIHBlZXJzID0gW10K
ICAgICAgICBkYXRhID0gcmVzcFsyMDpdCiAgICAgICAgZm9yIGkgaW4gcmFuZ2UoMCwgbGVuKGRhdGEpIC0gNSwgNik6CiAgICAg
ICAgICAgIHAgPSBzdHJ1Y3QudW5wYWNrKCchSCcsIGRhdGFbaSArIDQ6aSArIDZdKVswXQogICAgICAgICAgICBpZiBwOgogICAg
ICAgICAgICAgICAgcGVlcnMuYXBwZW5kKChzb2NrZXQuaW5ldF9udG9hKGRhdGFbaTppICsgNF0pLCBwKSkKICAgICAgICByZXR1
cm4gcGVlcnMKICAgIGV4Y2VwdCAoT1NFcnJvciwgVmFsdWVFcnJvciwgc3RydWN0LmVycm9yKToKICAgICAgICByZXR1cm4gW10K
ICAgIGZpbmFsbHk6CiAgICAgICAgc29jay5jbG9zZSgpCgoKZGVmIHN5bmNfZGF0YWJhc2VfdHJhY2tlcnMobGl2ZV90cmFja2Vy
cyk6CiAgICBpZiBub3Qgb3MucGF0aC5leGlzdHMoREJfUEFUSCk6CiAgICAgICAgcmV0dXJuIDAKICAgIHRyeToKICAgICAgICBj
b25uID0gc3FsaXRlMy5jb25uZWN0KERCX1BBVEgsIHRpbWVvdXQ9NS4wKQogICAgICAgIHRyeToKICAgICAgICAgICAgYyA9IGNv
bm4uY3Vyc29yKCkKICAgICAgICAgICAgdG9ycmVudHMgPSBjLmV4ZWN1dGUoJ1NFTEVDVCBpZCBGUk9NIHRvcnJlbnRzJykuZmV0
Y2hhbGwoKQogICAgICAgICAgICBpbnNlcnRlZCA9IDAKICAgICAgICAgICAgZm9yICh0aWQsKSBpbiB0b3JyZW50czoKICAgICAg
ICAgICAgICAgIGV4aXN0aW5nID0ge3VybGxpYi5wYXJzZS51bnF1b3RlKHUpLnN0cmlwKCkubG93ZXIoKQogICAgICAgICAgICAg
ICAgICAgICAgICAgICAgZm9yICh1LCkgaW4gYy5leGVjdXRlKCdTRUxFQ1QgdXJsIEZST00gYW5ub3VuY2VycyBXSEVSRSB0b3Jy
ZW50X2lkID0gPycsICh0aWQsKSl9CiAgICAgICAgICAgICAgICBmb3IgdHJrIGluIGxpdmVfdHJhY2tlcnNbOjYwXToKICAgICAg
ICAgICAgICAgICAgICBpZiB0cmsuc3RyaXAoKS5sb3dlcigpIG5vdCBpbiBleGlzdGluZzoKICAgICAgICAgICAgICAgICAgICAg
ICAgYy5leGVjdXRlKCdJTlNFUlQgSU5UTyBhbm5vdW5jZXJzICh0b3JyZW50X2lkLCB1cmwpIFZBTFVFUyAoPywgPyknLAogICAg
ICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgKHRpZCwgdXJsbGliLnBhcnNlLnF1b3RlKHRyay5zdHJpcCgpLCBzYWZlPSc6
Lz89JykpKQogICAgICAgICAgICAgICAgICAgICAgICBpbnNlcnRlZCArPSAxCiAgICAgICAgICAgIGNvbm4uY29tbWl0KCkKICAg
ICAgICBmaW5hbGx5OgogICAgICAgICAgICBjb25uLmNsb3NlKCkKICAgICAgICBpZiBpbnNlcnRlZDoKICAgICAgICAgICAgbG9n
LmluZm8oZidTeW5jaHJvbml6ZWQge2luc2VydGVkfSBuZXcgdHJhY2tlcnMgaW50byB0cmFja2VyLmRiIGFjcm9zcyB7bGVuKHRv
cnJlbnRzKX0gdG9ycmVudHMuJykKICAgICAgICByZXR1cm4gaW5zZXJ0ZWQKICAgIGV4Y2VwdCBFeGNlcHRpb24gYXMgZToKICAg
ICAgICBsb2cuZXJyb3IoZidFcnJvciBzeW5jaW5nIGRhdGFiYXNlIHRyYWNrZXJzOiB7ZX0nKQogICAgICAgIHJldHVybiAwCgoK
ZGVmIHVwZGF0ZV90cmFja2Vyc190ZXh0X2ZpbGVzKGxpdmVfdHJhY2tlcnMsIGRvd25sb2FkX2Rpcik6CiAgICB0cnk6CiAgICAg
ICAgYWxsX3VuaXF1ZSA9IHNldChsaXZlX3RyYWNrZXJzKQogICAgICAgIGlmIG9zLnBhdGguZXhpc3RzKERCX1BBVEgpOgogICAg
ICAgICAgICBjb25uID0gc3FsaXRlMy5jb25uZWN0KERCX1BBVEgsIHRpbWVvdXQ9NS4wKQogICAgICAgICAgICB0cnk6CiAgICAg
ICAgICAgICAgICBmb3IgKHUsKSBpbiBjb25uLmV4ZWN1dGUoJ1NFTEVDVCBESVNUSU5DVCB1cmwgRlJPTSBhbm5vdW5jZXJzJyk6
CiAgICAgICAgICAgICAgICAgICAgYWxsX3VuaXF1ZS5hZGQodXJsbGliLnBhcnNlLnVucXVvdGUodSkuc3RyaXAoKSkKICAgICAg
ICAgICAgZmluYWxseToKICAgICAgICAgICAgICAgIGNvbm4uY2xvc2UoKQogICAgICAgIGRzX2RlZmF1bHRzID0gc29ydGVkKHQg
Zm9yIHQgaW4gYWxsX3VuaXF1ZSBpZiBpc19kZWZhdWx0X2RzX3RyYWNrZXIodCkpCiAgICAgICAgb3RoZXJzID0gc29ydGVkKHQg
Zm9yIHQgaW4gYWxsX3VuaXF1ZSBpZiBub3QgaXNfZGVmYXVsdF9kc190cmFja2VyKHQpKQogICAgICAgIGJvZHkgPSAnXG4nLmpv
aW4oWwogICAgICAgICAgICAnPScgKiA4MCwKICAgICAgICAgICAgJyBET1dOTE9BRCBTVFVESU8gLSBBQ1RJVkUgVFJBQ0tFUiBM
SVNUIChDb21wYW5pb24gdjIpJywKICAgICAgICAgICAgZicgTGFzdCBVcGRhdGVkOiB7dGltZS5zdHJmdGltZSgiJVktJW0tJWQg
JUg6JU06JVMiKX0nLAogICAgICAgICAgICBmJyBUb3RhbCBUcmFja2VycyBNb25pdG9yZWQ6IHtsZW4oYWxsX3VuaXF1ZSl9JywK
ICAgICAgICAgICAgJyBTb3VyY2VzOiBuZXdUcmFja29uIChzdGFibGUgKyBsaXZlKSwgR2l0SHViIChuZ29zYW5nKSwgY29yZSBs
aXN0JywKICAgICAgICAgICAgJz0nICogODAsICcnLAogICAgICAgICAgICAnW1BBUlQgMV0gREVGQVVMVCBET1dOTE9BRCBTVFVE
SU8gVFJBQ0tFUlMgKFBST1RFQ1RFRCAtIE5FVkVSIENIQU5HRUQpJywKICAgICAgICAgICAgJy0nICogODAsICpkc19kZWZhdWx0
cywgJycsCiAgICAgICAgICAgICdbUEFSVCAyXSBBQ1RJVkUgUFVCTElDIFRSQUNLRVJTJywKICAgICAgICAgICAgJy0nICogODAs
ICpvdGhlcnMsICcnLCAnPScgKiA4MCwgJycsCiAgICAgICAgXSkKICAgICAgICB0YXJnZXRzID0gW0RFU0tUT1BfRklMRV0KICAg
ICAgICBpZiBkb3dubG9hZF9kaXIgYW5kIG9zLnBhdGguaXNkaXIoZG93bmxvYWRfZGlyKToKICAgICAgICAgICAgdGFyZ2V0cy5h
cHBlbmQob3MucGF0aC5qb2luKGRvd25sb2FkX2RpciwgJ3RyYWNrZXJzLnR4dCcpKQogICAgICAgIGZvciBwIGluIHRhcmdldHM6
CiAgICAgICAgICAgIHRyeToKICAgICAgICAgICAgICAgIHdpdGggb3BlbihwLCAndycsIGVuY29kaW5nPSd1dGYtOCcpIGFzIGY6
CiAgICAgICAgICAgICAgICAgICAgZi53cml0ZShib2R5KQogICAgICAgICAgICBleGNlcHQgT1NFcnJvcjoKICAgICAgICAgICAg
ICAgIHBhc3MKICAgIGV4Y2VwdCBFeGNlcHRpb24gYXMgZToKICAgICAgICBsb2cud2FybmluZyhmJ0NvdWxkIG5vdCB1cGRhdGUg
dHJhY2tlcnMudHh0IGZpbGVzOiB7ZX0nKQoKCmRlZiBpbmplY3RfcGVlcnMoaW5mb19oYXNoLCBwZWVycyk6CiAgICBpZiBub3Qg
cGVlcnMgb3Igbm90IG9zLnBhdGguZXhpc3RzKERCX1BBVEgpOgogICAgICAgIHJldHVybiAwCiAgICBjb25uID0gc3FsaXRlMy5j
b25uZWN0KERCX1BBVEgsIHRpbWVvdXQ9NS4wKQogICAgdHJ5OgogICAgICAgIGMgPSBjb25uLmN1cnNvcigpCiAgICAgICAgcm93
ID0gYy5leGVjdXRlKCdTRUxFQ1QgaWQgRlJPTSB0b3JyZW50cyBXSEVSRSBsb3dlcihpbmZvX2hhc2gpID0gbG93ZXIoPyknLCAo
aW5mb19oYXNoLCkpLmZldGNob25lKCkKICAgICAgICBpZiBub3Qgcm93OgogICAgICAgICAgICByZXR1cm4gMAogICAgICAgIHRp
ZCA9IHJvd1swXQogICAgICAgIGFubiA9IGMuZXhlY3V0ZSgnU0VMRUNUIGlkIEZST00gYW5ub3VuY2VycyBXSEVSRSB0b3JyZW50
X2lkID0gPyBMSU1JVCAxJywgKHRpZCwpKS5mZXRjaG9uZSgpCiAgICAgICAgaWYgbm90IGFubjoKICAgICAgICAgICAgcmV0dXJu
IDAKICAgICAgICBuID0gMAogICAgICAgIGZvciBpcCwgcG9ydCBpbiBwZWVyczoKICAgICAgICAgICAgdHJ5OgogICAgICAgICAg
ICAgICAgaXBfaW50ID0gc3RydWN0LnVucGFjaygnIUknLCBzb2NrZXQuaW5ldF9hdG9uKGlwKSlbMF0KICAgICAgICAgICAgICAg
IGMuZXhlY3V0ZSgnSU5TRVJUIE9SIElHTk9SRSBJTlRPIHBlZXJzIChhbm5vdW5jZXJfaWQsIHRvcnJlbnRfaWQsIGlwLCBwb3J0
KSBWQUxVRVMgKD8sID8sID8sID8pJywKICAgICAgICAgICAgICAgICAgICAgICAgICAoYW5uWzBdLCB0aWQsIGlwX2ludCwgcG9y
dCkpCiAgICAgICAgICAgICAgICBuICs9IGMucm93Y291bnQKICAgICAgICAgICAgZXhjZXB0IChPU0Vycm9yLCBzcWxpdGUzLkVy
cm9yKToKICAgICAgICAgICAgICAgIHBhc3MKICAgICAgICBjb25uLmNvbW1pdCgpCiAgICAgICAgcmV0dXJuIG4KICAgIGZpbmFs
bHk6CiAgICAgICAgY29ubi5jbG9zZSgpCgoKIyAtLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0t
LS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLQojIENvbXBhbmlvbgojIC0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0t
LS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tClRBU0tfS0VZUyA9IFsnZ2lkJywgJ3N0YXR1cycsICdp
bmZvSGFzaCcsICdjb25uZWN0aW9ucycsICdkb3dubG9hZFNwZWVkJywgJ2JpdHRvcnJlbnQnLAogICAgICAgICAgICAgJ251bVNl
ZWRlcnMnLCAndG90YWxMZW5ndGgnLCAnY29tcGxldGVkTGVuZ3RoJywgJ2Vycm9yQ29kZScsICdlcnJvck1lc3NhZ2UnLCAnZGly
J10KUkVBRERfT1BUSU9OX1dISVRFTElTVCA9IFsKICAgICdkaXInLCAnb3V0JywgJ2hlYWRlcicsICdyZWZlcmVyJywgJ3VzZXIt
YWdlbnQnLCAnc3BsaXQnLCAnbWF4LWNvbm5lY3Rpb24tcGVyLXNlcnZlcicsCiAgICAnbWluLXNwbGl0LXNpemUnLCAnY2hlY2st
Y2VydGlmaWNhdGUnLCAnaHR0cC11c2VyJywgJ2h0dHAtcGFzc3dkJywgJ2Z0cC11c2VyJywgJ2Z0cC1wYXNzd2QnLAogICAgJ2xv
YWQtY29va2llcycsICdhbGwtcHJveHknLCAnaHR0cC1wcm94eScsICdodHRwcy1wcm94eScsICdtYXgtZG93bmxvYWQtbGltaXQn
LAogICAgJ3NlbGVjdC1maWxlJywgJ2J0LXRyYWNrZXInLCAnc2VlZC10aW1lJywgJ3NlZWQtcmF0aW8nLCAnY2hlY2tzdW0nLApd
CgoKY2xhc3MgQ29tcGFuaW9uOgogICAgZGVmIF9faW5pdF9fKHNlbGYpOgogICAgICAgIHNlbGYuZCA9IERhZW1vbigpCiAgICAg
ICAgc2VsZi5yZWcgPSByZWFkX3JlZ2lzdHJ5KCkKICAgICAgICBzZWxmLnN0YXRlID0gbG9hZF9zdGF0ZSgpCiAgICAgICAgc2Vs
Zi5jdGwgPSBCYW5kd2lkdGhDb250cm9sbGVyKCkKICAgICAgICBzZWxmLm5pYyA9IE5pY0NvdW50ZXJzKCkKICAgICAgICBzZWxm
LnByb2JlID0gTmV0UHJvYmUoKQogICAgICAgIHNlbGYud29ya2VyID0gVGhyZWFkUG9vbEV4ZWN1dG9yKG1heF93b3JrZXJzPTEs
IHRocmVhZF9uYW1lX3ByZWZpeD0nYWNjZWwnKQogICAgICAgIHNlbGYudHJhY2tlcnMgPSBsaXN0KENPUkVfVFJBQ0tFUlMpCiAg
ICAgICAgc2VsZi50cmFja2Vyc19sb2NrID0gdGhyZWFkaW5nLkxvY2soKQogICAgICAgIHNlbGYubmV4dF90cmFja2VyX3JlZnJl
c2ggPSAwLjAKICAgICAgICBzZWxmLnRyYWNrZXJfcmVmcmVzaF9ydW5uaW5nID0gRmFsc2UKCiAgICAgICAgc2VsZi5kYWVtb25f
b2sgPSBGYWxzZQogICAgICAgIHNlbGYubGlzdGVuX3BvcnQgPSA1OTc1MQogICAgICAgIHNlbGYub3JpZ191cGxvYWQgPSBOb25l
ICAgICAgICMgdXNlcidzIHVwbG9hZCBsaW1pdCAoYnl0ZXMsIDAgPSB1bmxpbWl0ZWQpCiAgICAgICAgc2VsZi5tYW51YWxfZGxf
Y2FwID0gTm9uZSAgICAgIyB1c2VyJ3Mgb3duIEdVSSBkb3dubG9hZCBjYXAsIHJlc3BlY3RlZAogICAgICAgIHNlbGYuYXBwbGll
ZF9kbCA9IE5vbmUKICAgICAgICBzZWxmLmFwcGxpZWRfdWwgPSBOb25lCiAgICAgICAgc2VsZi53YXNfb25saW5lID0gVHJ1ZQog
ICAgICAgIHNlbGYub25saW5lX3NpbmNlID0gdGltZS50aW1lKCkKICAgICAgICBzZWxmLmtlZXBfYXdha2UgPSBGYWxzZQoKICAg
ICAgICBzZWxmLnRfZ2xvYmFsID0gMC4wCiAgICAgICAgc2VsZi50X3Rhc2tzID0gMC4wCiAgICAgICAgc2VsZi50X3JlY292ZXIg
PSAwLjAKICAgICAgICBzZWxmLnRfc3RhdHVzID0gMC4wCiAgICAgICAgc2VsZi5zdGFsbF9maXJzdF9zZWVuID0ge30KICAgICAg
ICBzZWxmLnN0YWxsX2xhc3RfYWN0aW9uID0ge30KICAgICAgICBzZWxmLnJlYW5ub3VuY2VkID0ge30KICAgICAgICBzZWxmLmxp
dmVfb3B0c19hcHBsaWVkID0gc2V0KCkKICAgICAgICBzZWxmLnJlYWRkX2NvdW50cyA9IHNlbGYuc3RhdGUuZ2V0KCdyZWFkZF9j
b3VudHMnLCB7fSkKICAgICAgICBzZWxmLnJlYWRkX25leHQgPSB7fQoKICAgICMgLS0tLS0tLS0tLS0tLS0tLSBvcHRpb25zIC0t
LS0tLS0tLS0tLS0tLS0KICAgIGRlZiBzeW5jX2dsb2JhbF9vcHRpb25zKHNlbGYpOgogICAgICAgIGcgPSBzZWxmLmQuY2FsbCgn
ZHMuZ2V0R2xvYmFsT3B0aW9uJykKICAgICAgICBzZWxmLmxpc3Rlbl9wb3J0ID0gaW50KGcuZ2V0KCdsaXN0ZW4tcG9ydCcsIHNl
bGYubGlzdGVuX3BvcnQpIG9yIHNlbGYubGlzdGVuX3BvcnQpCiAgICAgICAgZGlmZiA9IHt9CiAgICAgICAgZm9yIGssIHYgaW4g
UkVMSUFCSUxJVFlfT1BUSU9OUy5pdGVtcygpOgogICAgICAgICAgICBjdXIgPSBnLmdldChrKQogICAgICAgICAgICBpZiBjdXIg
aXMgTm9uZToKICAgICAgICAgICAgICAgIGNvbnRpbnVlCiAgICAgICAgICAgIGlmIHBhcnNlX3NpemUoY3VyKSAhPSBwYXJzZV9z
aXplKHYpOgogICAgICAgICAgICAgICAgZGlmZltrXSA9IHYKICAgICAgICBpZiBkaWZmOgogICAgICAgICAgICBzZWxmLmQuY2Fs
bCgnZHMuY2hhbmdlR2xvYmFsT3B0aW9uJywgZGlmZikKICAgICAgICAgICAgbG9nLmluZm8oZidBcHBsaWVkIHJlbGlhYmlsaXR5
L3NwZWVkIHByb2ZpbGU6IHtkaWZmfScpCgogICAgICAgIGN1cl9kbCA9IHBhcnNlX3NpemUoZy5nZXQoJ21heC1vdmVyYWxsLWRv
d25sb2FkLWxpbWl0JywgJzAnKSkgb3IgMAogICAgICAgIGN1cl91bCA9IHBhcnNlX3NpemUoZy5nZXQoJ21heC1vdmVyYWxsLXVw
bG9hZC1saW1pdCcsICcwJykpIG9yIDAKCiAgICAgICAgIyBXb3JrIG91dCB0aGUgdXNlcidzIG93biB1cGxvYWQgbGltaXQgKGln
bm9yZSB2YWx1ZXMgd2Ugc2V0IG91cnNlbHZlcykKICAgICAgICBpZiBzZWxmLm9yaWdfdXBsb2FkIGlzIE5vbmU6CiAgICAgICAg
ICAgIHN0X2FwcGxpZWQgPSBzZWxmLnN0YXRlLmdldCgnYXBwbGllZF91bCcpCiAgICAgICAgICAgIGlmIHN0X2FwcGxpZWQgaXMg
bm90IE5vbmUgYW5kIGN1cl91bCA9PSBzdF9hcHBsaWVkIGFuZCAnb3JpZ191cGxvYWQnIGluIHNlbGYuc3RhdGU6CiAgICAgICAg
ICAgICAgICBzZWxmLm9yaWdfdXBsb2FkID0gc2VsZi5zdGF0ZVsnb3JpZ191cGxvYWQnXQogICAgICAgICAgICBlbHNlOgogICAg
ICAgICAgICAgICAgc2VsZi5vcmlnX3VwbG9hZCA9IGN1cl91bAogICAgICAgICAgICBzZWxmLmFwcGxpZWRfdWwgPSBjdXJfdWwK
ICAgICAgICAgICAgc3RfZGwgPSBzZWxmLnN0YXRlLmdldCgnYXBwbGllZF9kbCcpCiAgICAgICAgICAgIGlmIGN1cl9kbCBhbmQg
c3RfZGwgaXMgbm90IE5vbmUgYW5kIGN1cl9kbCA9PSBzdF9kbDoKICAgICAgICAgICAgICAgIGN1cl9kbCA9IDAgICAjIGxlZnRv
dmVyIGZyb20gYSBwcmV2aW91cyBydW4gdGhhdCBkaWVkIHdoaWxlIHlpZWxkaW5nCiAgICAgICAgICAgICAgICBzZWxmLm1hbnVh
bF9kbF9jYXAgPSBzZWxmLnN0YXRlLmdldCgnbWFudWFsX2RsX2NhcCcpCiAgICAgICAgICAgIGVsaWYgY3VyX2RsOgogICAgICAg
ICAgICAgICAgc2VsZi5tYW51YWxfZGxfY2FwID0gY3VyX2RsCiAgICAgICAgICAgICAgICBsb2cuaW5mbyhmJ1Jlc3BlY3Rpbmcg
bWFudWFsIGRvd25sb2FkIGNhcCBzZXQgaW4gRG93bmxvYWQgU3R1ZGlvOiB7Zm10X3JhdGUoY3VyX2RsKX0nKQogICAgICAgICAg
ICBzZWxmLmFwcGxpZWRfZGwgPSBOb25lICAjIGZvcmNlIGZpcnN0IGFwcGx5CiAgICAgICAgZWxzZToKICAgICAgICAgICAgaWYg
c2VsZi5hcHBsaWVkX3VsIGlzIG5vdCBOb25lIGFuZCBjdXJfdWwgIT0gc2VsZi5hcHBsaWVkX3VsOgogICAgICAgICAgICAgICAg
c2VsZi5vcmlnX3VwbG9hZCA9IGN1cl91bAogICAgICAgICAgICAgICAgc2VsZi5hcHBsaWVkX3VsID0gY3VyX3VsCiAgICAgICAg
ICAgICAgICBsb2cuaW5mbyhmJ1VzZXIgY2hhbmdlZCB1cGxvYWQgbGltaXQgdG8ge2ZtdF9yYXRlKGN1cl91bCl9JykKICAgICAg
ICAgICAgaWYgc2VsZi5hcHBsaWVkX2RsIGlzIG5vdCBOb25lIGFuZCBjdXJfZGwgIT0gc2VsZi5hcHBsaWVkX2RsOgogICAgICAg
ICAgICAgICAgc2VsZi5tYW51YWxfZGxfY2FwID0gY3VyX2RsIG9yIE5vbmUKICAgICAgICAgICAgICAgIHNlbGYuYXBwbGllZF9k
bCA9IGN1cl9kbAogICAgICAgICAgICAgICAgbG9nLmluZm8oZidVc2VyIGNoYW5nZWQgZG93bmxvYWQgY2FwIHRvIHtmbXRfcmF0
ZShjdXJfZGwpfScpCiAgICAgICAgc2VsZi5wZXJzaXN0KCkKCiAgICBkZWYgcGVyc2lzdChzZWxmKToKICAgICAgICBzZWxmLnN0
YXRlLnVwZGF0ZSh7CiAgICAgICAgICAgICdvcmlnX3VwbG9hZCc6IHNlbGYub3JpZ191cGxvYWQsICdhcHBsaWVkX3VsJzogc2Vs
Zi5hcHBsaWVkX3VsLAogICAgICAgICAgICAnYXBwbGllZF9kbCc6IHNlbGYuYXBwbGllZF9kbCwgJ21hbnVhbF9kbF9jYXAnOiBz
ZWxmLm1hbnVhbF9kbF9jYXAsCiAgICAgICAgICAgICdyZWFkZF9jb3VudHMnOiBzZWxmLnJlYWRkX2NvdW50cywKICAgICAgICB9
KQogICAgICAgIHNhdmVfc3RhdGUoc2VsZi5zdGF0ZSkKCiAgICBkZWYgYXBwbHlfbGltaXRzKHNlbGYsIGRsLCB1bCk6CiAgICAg
ICAgY2hhbmdlcyA9IHt9CiAgICAgICAgaWYgc2VsZi5tYW51YWxfZGxfY2FwOgogICAgICAgICAgICBkbCA9IG1pbihkbCwgc2Vs
Zi5tYW51YWxfZGxfY2FwKSBpZiBkbCBlbHNlIHNlbGYubWFudWFsX2RsX2NhcAogICAgICAgIGlmIHNlbGYuYXBwbGllZF9kbCBp
cyBOb25lIG9yIHNlbGYuX2RpZmZlcnMoZGwsIHNlbGYuYXBwbGllZF9kbCk6CiAgICAgICAgICAgIGNoYW5nZXNbJ21heC1vdmVy
YWxsLWRvd25sb2FkLWxpbWl0J10gPSBzdHIoaW50KGRsKSkKICAgICAgICBpZiBzZWxmLmFwcGxpZWRfdWwgaXMgTm9uZSBvciBz
ZWxmLl9kaWZmZXJzKHVsLCBzZWxmLmFwcGxpZWRfdWwpOgogICAgICAgICAgICBjaGFuZ2VzWydtYXgtb3ZlcmFsbC11cGxvYWQt
bGltaXQnXSA9IHN0cihpbnQodWwpKQogICAgICAgIGlmIGNoYW5nZXM6CiAgICAgICAgICAgIHNlbGYuZC5jYWxsKCdkcy5jaGFu
Z2VHbG9iYWxPcHRpb24nLCBjaGFuZ2VzKQogICAgICAgICAgICBpZiAnbWF4LW92ZXJhbGwtZG93bmxvYWQtbGltaXQnIGluIGNo
YW5nZXM6CiAgICAgICAgICAgICAgICBzZWxmLmFwcGxpZWRfZGwgPSBpbnQoZGwpCiAgICAgICAgICAgIGlmICdtYXgtb3ZlcmFs
bC11cGxvYWQtbGltaXQnIGluIGNoYW5nZXM6CiAgICAgICAgICAgICAgICBzZWxmLmFwcGxpZWRfdWwgPSBpbnQodWwpCiAgICAg
ICAgICAgIHNlbGYucGVyc2lzdCgpCgogICAgQHN0YXRpY21ldGhvZAogICAgZGVmIF9kaWZmZXJzKGEsIGIpOgogICAgICAgIGlm
IChhID09IDApICE9IChiID09IDApOgogICAgICAgICAgICByZXR1cm4gVHJ1ZQogICAgICAgIGlmIGEgPT0gMDoKICAgICAgICAg
ICAgcmV0dXJuIEZhbHNlCiAgICAgICAgcmV0dXJuIGFicyhhIC0gYikgLyBtYXgoYSwgYikgPiAwLjA4CgogICAgZGVmIHJlc3Rv
cmVfbGltaXRzKHNlbGYpOgogICAgICAgIHRyeToKICAgICAgICAgICAgc2VsZi5hcHBseV9saW1pdHMoc2VsZi5tYW51YWxfZGxf
Y2FwIG9yIDAsIHNlbGYub3JpZ191cGxvYWQgb3IgMCkKICAgICAgICBleGNlcHQgRXhjZXB0aW9uOgogICAgICAgICAgICBwYXNz
CgogICAgIyAtLS0tLS0tLS0tLS0tLS0tIGJhbmR3aWR0aCAtLS0tLS0tLS0tLS0tLS0tCiAgICBkZWYgbWFuYWdlX2JhbmR3aWR0
aChzZWxmLCBub3csIHN0YXQpOgogICAgICAgIGRzX2RsID0gaW50KHN0YXQuZ2V0KCdkb3dubG9hZFNwZWVkJywgMCkpCiAgICAg
ICAgZHNfdWwgPSBpbnQoc3RhdC5nZXQoJ3VwbG9hZFNwZWVkJywgMCkpCiAgICAgICAgcngsIHR4ID0gc2VsZi5uaWMuc2FtcGxl
KG5vdykKICAgICAgICBvbmxpbmUsIHJ0dCwgYmFzZSA9IHNlbGYucHJvYmUuc25hcHNob3QoKQogICAgICAgIGZnID0gZm9yZWdy
b3VuZF9wcm9jZXNzX25hbWUoKQogICAgICAgIGlkbGUgPSB1c2VyX2lkbGVfc2Vjb25kcygpCiAgICAgICAgcHJldl9tb2RlID0g
c2VsZi5jdGwubW9kZQogICAgICAgIGRsLCB5aWVsZF91bCA9IHNlbGYuY3RsLnVwZGF0ZShub3csIHJ4LCB0eCwgZHNfZGwsIGRz
X3VsLCBpZGxlLCBmZywgcnR0LCBiYXNlKQogICAgICAgIHVsID0gc2VsZi5jdGwudXBsb2FkX2NhcChzZWxmLm9yaWdfdXBsb2Fk
KSBpZiB5aWVsZF91bCBlbHNlIChzZWxmLm9yaWdfdXBsb2FkIG9yIDApCiAgICAgICAgc2VsZi5hcHBseV9saW1pdHMoZGwsIHVs
KQogICAgICAgIGlmIHNlbGYuY3RsLm1vZGUgIT0gcHJldl9tb2RlOgogICAgICAgICAgICBpZiBzZWxmLmN0bC5tb2RlID09ICdZ
SUVMRCc6CiAgICAgICAgICAgICAgICBsb2cuaW5mbyhmJ0JhbmR3aWR0aCAtPiBZSUVMRCAoe3NlbGYuY3RsLnJlYXNvbn0pOiBk
b3dubG9hZCB7Zm10X3JhdGUoZGwpfSwgJwogICAgICAgICAgICAgICAgICAgICAgICAgZid1cGxvYWQge2ZtdF9yYXRlKHVsKX0g
KGxpbmsgZXN0LiB7Zm10X3JhdGUoc2VsZi5jdGwuY2FwX2VzdCl9KScpCiAgICAgICAgICAgIGVsc2U6CiAgICAgICAgICAgICAg
ICBsb2cuaW5mbygnQmFuZHdpZHRoIC0+IEZVTEw6IHlvdSBhcmUgbm90IHVzaW5nIHRoZSBuZXR3b3JrLCBkb3dubG9hZGluZyBh
dCAxMDAlJykKICAgICAgICBpZiBub3cgLSBzZWxmLnRfc3RhdHVzID4gMzAwOgogICAgICAgICAgICBzZWxmLnRfc3RhdHVzID0g
bm93CiAgICAgICAgICAgIGxvZy5pbmZvKGYnU3RhdHVzOiBtb2RlPXtzZWxmLmN0bC5tb2RlfSBkc19kbD17Zm10X3NwZWVkKGRz
X2RsKX0gbmljX3J4PXtmbXRfc3BlZWQocnggb3IgMCl9ICcKICAgICAgICAgICAgICAgICAgICAgZidvdGhlcj17Zm10X3NwZWVk
KHNlbGYuY3RsLm90aGVyX2VtYSl9IHJ0dD17cnR0IGFuZCByb3VuZChydHQpfW1zIGJhc2U9e2Jhc2UgYW5kIHJvdW5kKGJhc2Up
fW1zICcKICAgICAgICAgICAgICAgICAgICAgZidsaW1pdD17Zm10X3JhdGUoc2VsZi5hcHBsaWVkX2RsKX0gb25saW5lPXtvbmxp
bmV9JykKCiAgICAjIC0tLS0tLS0tLS0tLS0tLS0gdGFza3MgLS0tLS0tLS0tLS0tLS0tLQogICAgZGVmIHNjYW5fdGFza3Moc2Vs
Ziwgbm93LCBvbmxpbmUpOgogICAgICAgIGFjdGl2ZSA9IHNlbGYuZC5jYWxsKCdkcy50ZWxsQWN0aXZlJywgVEFTS19LRVlTKSBv
ciBbXQogICAgICAgIGp1c3RfcmVjb25uZWN0ZWQgPSBvbmxpbmUgYW5kIG5vdyAtIHNlbGYub25saW5lX3NpbmNlIDwgMTIwCiAg
ICAgICAgYWxpdmUgPSBzZXQoKQogICAgICAgIGZvciB0IGluIGFjdGl2ZToKICAgICAgICAgICAgZ2lkID0gdC5nZXQoJ2dpZCcp
CiAgICAgICAgICAgIGFsaXZlLmFkZChnaWQpCiAgICAgICAgICAgIGJ0ID0gdC5nZXQoJ2JpdHRvcnJlbnQnKQogICAgICAgICAg
ICBpZiBidCBpcyBOb25lOgogICAgICAgICAgICAgICAgY29udGludWUKICAgICAgICAgICAgaWYgZ2lkIG5vdCBpbiBzZWxmLmxp
dmVfb3B0c19hcHBsaWVkOgogICAgICAgICAgICAgICAgdHJ5OgogICAgICAgICAgICAgICAgICAgIHNlbGYuZC5jYWxsKCdkcy5j
aGFuZ2VPcHRpb24nLCBnaWQsIExJVkVfVEFTS19PUFRJT05TKQogICAgICAgICAgICAgICAgZXhjZXB0IFJwY0Vycm9yOgogICAg
ICAgICAgICAgICAgICAgIHBhc3MKICAgICAgICAgICAgICAgIHNlbGYubGl2ZV9vcHRzX2FwcGxpZWQuYWRkKGdpZCkKICAgICAg
ICAgICAgY29ubnMgPSBpbnQodC5nZXQoJ2Nvbm5lY3Rpb25zJywgMCkpCiAgICAgICAgICAgIGlzX21ldGEgPSAnaW5mbycgbm90
IGluIGJ0CiAgICAgICAgICAgIGlmIGNvbm5zID4gMCBhbmQgbm90IGlzX21ldGE6CiAgICAgICAgICAgICAgICBzZWxmLnN0YWxs
X2ZpcnN0X3NlZW4ucG9wKGdpZCwgTm9uZSkKICAgICAgICAgICAgICAgIGNvbnRpbnVlCiAgICAgICAgICAgIGlmIG5vdCBvbmxp
bmU6CiAgICAgICAgICAgICAgICBjb250aW51ZQogICAgICAgICAgICBmaXJzdCA9IHNlbGYuc3RhbGxfZmlyc3Rfc2Vlbi5zZXRk
ZWZhdWx0KGdpZCwgbm93KQogICAgICAgICAgICBzdGFsbGVkX2ZvciA9IG5vdyAtIGZpcnN0CiAgICAgICAgICAgICMgQWZ0ZXIg
YSByZWNvbm5lY3Q6IGZvcmNlIGEgcmUtYW5ub3VuY2Ugb25jZSAocGF1c2UvdW5wYXVzZSkKICAgICAgICAgICAgaWYgKG5vdCBp
c19tZXRhIGFuZCBjb25ucyA9PSAwIGFuZCBqdXN0X3JlY29ubmVjdGVkIGFuZCBzdGFsbGVkX2ZvciA+IDMwCiAgICAgICAgICAg
ICAgICAgICAgYW5kIG5vdyAtIHNlbGYucmVhbm5vdW5jZWQuZ2V0KGdpZCwgMCkgPiBSRUFOTk9VTkNFX0NPT0xET1dOX1MpOgog
ICAgICAgICAgICAgICAgc2VsZi5yZWFubm91bmNlZFtnaWRdID0gbm93CiAgICAgICAgICAgICAgICBzZWxmLndvcmtlci5zdWJt
aXQoc2VsZi5yZWFubm91bmNlLCBnaWQpCiAgICAgICAgICAgICAgICBjb250aW51ZQogICAgICAgICAgICBpZiBzdGFsbGVkX2Zv
ciA+IFNUQUxMX0dSQUNFX1MgYW5kIG5vdyAtIHNlbGYuc3RhbGxfbGFzdF9hY3Rpb24uZ2V0KGdpZCwgMCkgPiBTVEFMTF9DT09M
RE9XTl9TOgogICAgICAgICAgICAgICAgc2VsZi5zdGFsbF9sYXN0X2FjdGlvbltnaWRdID0gbm93CiAgICAgICAgICAgICAgICBz
ZWxmLndvcmtlci5zdWJtaXQoc2VsZi5hY2NlbGVyYXRlLCBnaWQsIHQuZ2V0KCdpbmZvSGFzaCcsICcnKSwgaXNfbWV0YSkKICAg
ICAgICBmb3IgZCBpbiAoc2VsZi5zdGFsbF9maXJzdF9zZWVuLCk6CiAgICAgICAgICAgIGZvciBnaWQgaW4gbGlzdChkKToKICAg
ICAgICAgICAgICAgIGlmIGdpZCBub3QgaW4gYWxpdmU6CiAgICAgICAgICAgICAgICAgICAgZC5wb3AoZ2lkLCBOb25lKQogICAg
ICAgIHNlbGYubGl2ZV9vcHRzX2FwcGxpZWQgJj0gYWxpdmUKICAgICAgICByZXR1cm4gbGVuKGFjdGl2ZSkKCiAgICBkZWYgcmVh
bm5vdW5jZShzZWxmLCBnaWQpOgogICAgICAgIHRyeToKICAgICAgICAgICAgc2VsZi5kLmNhbGwoJ2RzLnBhdXNlJywgZ2lkKQog
ICAgICAgICAgICBmb3IgXyBpbiByYW5nZSgyMCk6CiAgICAgICAgICAgICAgICB0aW1lLnNsZWVwKDAuNSkKICAgICAgICAgICAg
ICAgIHN0ID0gc2VsZi5kLmNhbGwoJ2RzLnRlbGxTdGF0dXMnLCBnaWQsIFsnc3RhdHVzJ10pCiAgICAgICAgICAgICAgICBpZiBz
dC5nZXQoJ3N0YXR1cycpID09ICdwYXVzZWQnOgogICAgICAgICAgICAgICAgICAgIGJyZWFrCiAgICAgICAgICAgIHNlbGYuZC5j
YWxsKCdkcy51bnBhdXNlJywgZ2lkKQogICAgICAgICAgICBsb2cuaW5mbyhmJ1JlY29ubmVjdGVkOiBmb3JjZWQgcmUtYW5ub3Vu
Y2UgZm9yIHRvcnJlbnQge2dpZH0nKQogICAgICAgIGV4Y2VwdCBFeGNlcHRpb24gYXMgZToKICAgICAgICAgICAgbG9nLndhcm5p
bmcoZidSZS1hbm5vdW5jZSBmYWlsZWQgZm9yIHtnaWR9OiB7ZX0nKQoKICAgIGRlZiBhY2NlbGVyYXRlKHNlbGYsIGdpZCwgaW5m
b19oYXNoLCBpc19tZXRhKToKICAgICAgICB0cnk6CiAgICAgICAgICAgIHdpdGggc2VsZi50cmFja2Vyc19sb2NrOgogICAgICAg
ICAgICAgICAgdHJhY2tlcnMgPSBsaXN0KHNlbGYudHJhY2tlcnMpCiAgICAgICAgICAgIG9wdHMgPSBzZWxmLmQuY2FsbCgnZHMu
Z2V0T3B0aW9uJywgZ2lkKQogICAgICAgICAgICBjdXJyZW50ID0gc2V0KGZpbHRlcihOb25lLCAob3B0cy5nZXQoJ2J0LXRyYWNr
ZXInKSBvciAnJykuc3BsaXQoJywnKSkpCiAgICAgICAgICAgIHdhbnRlZCA9IFt0IGZvciB0IGluIHRyYWNrZXJzIGlmIG5vdCBp
c19kZWZhdWx0X2RzX3RyYWNrZXIodCldWzozMF0KICAgICAgICAgICAgaWYgbm90IHNldCh3YW50ZWQpIDw9IGN1cnJlbnQ6CiAg
ICAgICAgICAgICAgICAjIE5PVEU6IGNoYW5naW5nIGJ0LXRyYWNrZXIgcmVzdGFydHMgdGhlIHRhc2sgaW4gYXJpYTIsIHNvIGRv
IGl0IE9OQ0UuCiAgICAgICAgICAgICAgICBtZXJnZWQgPSBsaXN0KGN1cnJlbnQpICsgW3QgZm9yIHQgaW4gd2FudGVkIGlmIHQg
bm90IGluIGN1cnJlbnRdCiAgICAgICAgICAgICAgICBzZWxmLmQuY2FsbCgnZHMuY2hhbmdlT3B0aW9uJywgZ2lkLCB7J2J0LXRy
YWNrZXInOiAnLCcuam9pbihtZXJnZWQpLCAnYnQtZXhjbHVkZS10cmFja2VyJzogJyd9KQogICAgICAgICAgICAgICAgbG9nLmlu
Zm8oZidTdGFsbGVkIHRvcnJlbnQge2dpZH0gKHsibWV0YWRhdGEiIGlmIGlzX21ldGEgZWxzZSAibm8gcGVlcnMifSk6IGFkZGVk
IHtsZW4obWVyZ2VkKSAtIGxlbihjdXJyZW50KX0gdHJhY2tlcnMnKQogICAgICAgICAgICBpZiBpbmZvX2hhc2g6CiAgICAgICAg
ICAgICAgICB1ZHAgPSBbdCBmb3IgdCBpbiB0cmFja2VycyBpZiB0LnN0YXJ0c3dpdGgoJ3VkcDovLycpXVs6NDBdCiAgICAgICAg
ICAgICAgICBwZWVycyA9IFtdCiAgICAgICAgICAgICAgICB3aXRoIFRocmVhZFBvb2xFeGVjdXRvcihtYXhfd29ya2Vycz0xMiwg
dGhyZWFkX25hbWVfcHJlZml4PSd1ZHAnKSBhcyBleDoKICAgICAgICAgICAgICAgICAgICBmdXRzID0gW10KICAgICAgICAgICAg
ICAgICAgICBmb3IgdHJrIGluIHVkcDoKICAgICAgICAgICAgICAgICAgICAgICAgcCA9IHVybGxpYi5wYXJzZS51cmxwYXJzZSh0
cmspCiAgICAgICAgICAgICAgICAgICAgICAgIGlmIHAuaG9zdG5hbWU6CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBmdXRz
LmFwcGVuZChleC5zdWJtaXQocXVlcnlfdWRwX3RyYWNrZXIsIHAuaG9zdG5hbWUsIHAucG9ydCBvciA2OTY5LCBpbmZvX2hhc2gs
IHNlbGYubGlzdGVuX3BvcnQpKQogICAgICAgICAgICAgICAgICAgIGZvciBmIGluIGZ1dHM6CiAgICAgICAgICAgICAgICAgICAg
ICAgIHBlZXJzLmV4dGVuZChmLnJlc3VsdCgpKQogICAgICAgICAgICAgICAgcGVlcnMgPSBsaXN0KGRpY3QuZnJvbWtleXMocGVl
cnMpKVs6MzAwXQogICAgICAgICAgICAgICAgbiA9IGluamVjdF9wZWVycyhpbmZvX2hhc2gsIHBlZXJzKQogICAgICAgICAgICAg
ICAgbG9nLmluZm8oZidQZWVyIHNjcmFwZSBmb3Ige2luZm9faGFzaFs6MTJdfS4uLjoge2xlbihwZWVycyl9IHBlZXJzIGZvdW5k
LCB7bn0gbmV3IGluamVjdGVkJykKICAgICAgICBleGNlcHQgRXhjZXB0aW9uIGFzIGU6CiAgICAgICAgICAgIGxvZy53YXJuaW5n
KGYnQWNjZWxlcmF0ZSBmYWlsZWQgZm9yIHtnaWR9OiB7ZX0nKQoKICAgIGRlZiByZWNvdmVyX2ZhaWxlZChzZWxmKToKICAgICAg
ICBzdG9wcGVkID0gc2VsZi5kLmNhbGwoJ2RzLnRlbGxTdG9wcGVkJywgMCwgMjAwLAogICAgICAgICAgICAgICAgICAgICAgICAg
ICAgICBbJ2dpZCcsICdzdGF0dXMnLCAnZXJyb3JDb2RlJywgJ2Vycm9yTWVzc2FnZScsICdmaWxlcycsICdpbmZvSGFzaCcsICdi
aXR0b3JyZW50JywgJ2RpciddKSBvciBbXQogICAgICAgIGZvciB0IGluIHN0b3BwZWQ6CiAgICAgICAgICAgIGlmIHQuZ2V0KCdz
dGF0dXMnKSAhPSAnZXJyb3InIG9yIHN0cih0LmdldCgnZXJyb3JDb2RlJykpIG5vdCBpbiBSRUNPVkVSQUJMRV9FUlJPUlM6CiAg
ICAgICAgICAgICAgICBjb250aW51ZQogICAgICAgICAgICBnaWQgPSB0WydnaWQnXQogICAgICAgICAgICBpbmZvX2hhc2ggPSB0
LmdldCgnaW5mb0hhc2gnKQogICAgICAgICAgICBmaWxlcyA9IHQuZ2V0KCdmaWxlcycpIG9yIFtdCiAgICAgICAgICAgIGlmIGlu
Zm9faGFzaDoKICAgICAgICAgICAgICAgIGtleSA9ICdidDonICsgaW5mb19oYXNoCiAgICAgICAgICAgICAgICB1cmlzID0gW2Yn
bWFnbmV0Oj94dD11cm46YnRpaDp7aW5mb19oYXNofSddCiAgICAgICAgICAgIGVsc2U6CiAgICAgICAgICAgICAgICB1cmlzID0g
bGlzdChkaWN0LmZyb21rZXlzKHVbJ3VyaSddIGZvciBmIGluIGZpbGVzIGZvciB1IGluIGYuZ2V0KCd1cmlzJywgW10pIGlmIHUu
Z2V0KCd1cmknKSkpCiAgICAgICAgICAgICAgICBpZiBub3QgdXJpczoKICAgICAgICAgICAgICAgICAgICBjb250aW51ZQogICAg
ICAgICAgICAgICAga2V5ID0gdXJpc1swXQogICAgICAgICAgICBpZiBzZWxmLnJlYWRkX2NvdW50cy5nZXQoa2V5LCAwKSA+PSBN
QVhfUkVBRERfUEVSX0lURU06CiAgICAgICAgICAgICAgICBjb250aW51ZQogICAgICAgICAgICAjIGV4cG9uZW50aWFsIGJhY2st
b2ZmIHBlciBpdGVtOiAxNXMsIDMwcywgNjBzIC4uLiBtYXggMTAgbWluCiAgICAgICAgICAgIG5fcHJldiA9IHNlbGYucmVhZGRf
Y291bnRzLmdldChrZXksIDApCiAgICAgICAgICAgIGlmIHRpbWUudGltZSgpIDwgc2VsZi5yZWFkZF9uZXh0LmdldChrZXksIDAp
OgogICAgICAgICAgICAgICAgY29udGludWUKICAgICAgICAgICAgc2VsZi5yZWFkZF9uZXh0W2tleV0gPSB0aW1lLnRpbWUoKSAr
IG1pbigxNSAqICgyICoqIG5fcHJldiksIDYwMCkKICAgICAgICAgICAgdHJ5OgogICAgICAgICAgICAgICAgb2xkID0gc2VsZi5k
LmNhbGwoJ2RzLmdldE9wdGlvbicsIGdpZCkgb3Ige30KICAgICAgICAgICAgICAgIG9wdHMgPSB7azogb2xkW2tdIGZvciBrIGlu
IFJFQUREX09QVElPTl9XSElURUxJU1QgaWYgayBpbiBvbGR9CiAgICAgICAgICAgICAgICBpZiBub3QgaW5mb19oYXNoIGFuZCAn
b3V0JyBub3QgaW4gb3B0cyBhbmQgZmlsZXMgYW5kIGZpbGVzWzBdLmdldCgncGF0aCcpOgogICAgICAgICAgICAgICAgICAgIG9w
dHNbJ291dCddID0gb3MucGF0aC5iYXNlbmFtZShmaWxlc1swXVsncGF0aCddKQogICAgICAgICAgICAgICAgbmV3X2dpZCA9IHNl
bGYuZC5jYWxsKCdkcy5hZGRVcmknLCB1cmlzLCBvcHRzKQogICAgICAgICAgICAgICAgc2VsZi5kLmNhbGwoJ2RzLnJlbW92ZURv
d25sb2FkUmVzdWx0JywgZ2lkKQogICAgICAgICAgICAgICAgc2VsZi5yZWFkZF9jb3VudHNba2V5XSA9IHNlbGYucmVhZGRfY291
bnRzLmdldChrZXksIDApICsgMQogICAgICAgICAgICAgICAgbmFtZSA9IG9wdHMuZ2V0KCdvdXQnKSBvciAodC5nZXQoJ2JpdHRv
cnJlbnQnLCB7fSkuZ2V0KCdpbmZvJywge30pIG9yIHt9KS5nZXQoJ25hbWUnKSBvciBrZXlbOjYwXQogICAgICAgICAgICAgICAg
bG9nLmluZm8oZidSZWNvdmVyZWQgZG93bmxvYWQgdGhhdCBmYWlsZWQgb2ZmbGluZSAoe3QuZ2V0KCJlcnJvck1lc3NhZ2UiKX0p
OiB7bmFtZX0gLT4gbmV3IGdpZCB7bmV3X2dpZH0nKQogICAgICAgICAgICBleGNlcHQgRXhjZXB0aW9uIGFzIGU6CiAgICAgICAg
ICAgICAgICBsb2cud2FybmluZyhmJ0NvdWxkIG5vdCByZWNvdmVyIHtnaWR9OiB7ZX0nKQogICAgICAgIGlmIGxlbihzZWxmLnJl
YWRkX2NvdW50cykgPiA1MDA6CiAgICAgICAgICAgIHNlbGYucmVhZGRfY291bnRzID0gZGljdChsaXN0KHNlbGYucmVhZGRfY291
bnRzLml0ZW1zKCkpWy0yMDA6XSkKICAgICAgICBzZWxmLnBlcnNpc3QoKQoKICAgICMgLS0tLS0tLS0tLS0tLS0tLSB0cmFja2Vy
cyAtLS0tLS0tLS0tLS0tLS0tCiAgICBkZWYgbWF5YmVfcmVmcmVzaF90cmFja2VycyhzZWxmLCBub3csIG9ubGluZSk6CiAgICAg
ICAgaWYgc2VsZi50cmFja2VyX3JlZnJlc2hfcnVubmluZyBvciBub3cgPCBzZWxmLm5leHRfdHJhY2tlcl9yZWZyZXNoIG9yIG5v
dCBvbmxpbmU6CiAgICAgICAgICAgIHJldHVybgogICAgICAgIHNlbGYudHJhY2tlcl9yZWZyZXNoX3J1bm5pbmcgPSBUcnVlCgog
ICAgICAgIGRlZiBqb2IoKToKICAgICAgICAgICAgdHJ5OgogICAgICAgICAgICAgICAgbG9nLmluZm8oJ1JlZnJlc2hpbmcgdHJh
Y2tlcnMgZnJvbSBuZXdUcmFja29uIGFuZCBvbmxpbmUgc291cmNlcy4uLicpCiAgICAgICAgICAgICAgICBsc3QsIG9rID0gZmV0
Y2hfb25saW5lX3RyYWNrZXJzKCkKICAgICAgICAgICAgICAgIHdpdGggc2VsZi50cmFja2Vyc19sb2NrOgogICAgICAgICAgICAg
ICAgICAgIGlmIG9rOgogICAgICAgICAgICAgICAgICAgICAgICBzZWxmLnRyYWNrZXJzID0gbHN0CiAgICAgICAgICAgICAgICAg
ICAgc25hcHNob3QgPSBsaXN0KHNlbGYudHJhY2tlcnMpCiAgICAgICAgICAgICAgICBzeW5jX2RhdGFiYXNlX3RyYWNrZXJzKHNu
YXBzaG90KQogICAgICAgICAgICAgICAgdXBkYXRlX3RyYWNrZXJzX3RleHRfZmlsZXMoc25hcHNob3QsIHNlbGYucmVnLmdldCgn
ZG93bmxvYWRfZGlyJykpCiAgICAgICAgICAgICAgICBzZWxmLm5leHRfdHJhY2tlcl9yZWZyZXNoID0gdGltZS50aW1lKCkgKyAo
VFJBQ0tFUl9SRUZSRVNIX09LX1MgaWYgb2sgZWxzZSBUUkFDS0VSX1JFRlJFU0hfRkFJTF9TKQogICAgICAgICAgICAgICAgaWYg
bm90IG9rOgogICAgICAgICAgICAgICAgICAgIGxvZy5pbmZvKGYnVHJhY2tlciBzb3VyY2VzIHVucmVhY2hhYmxlOyByZXRyeWlu
ZyBpbiB7VFJBQ0tFUl9SRUZSRVNIX0ZBSUxfUyAvLyA2MH0gbWluJykKICAgICAgICAgICAgZmluYWxseToKICAgICAgICAgICAg
ICAgIHNlbGYudHJhY2tlcl9yZWZyZXNoX3J1bm5pbmcgPSBGYWxzZQoKICAgICAgICB0aHJlYWRpbmcuVGhyZWFkKHRhcmdldD1q
b2IsIGRhZW1vbj1UcnVlLCBuYW1lPSd0cmFja2VycycpLnN0YXJ0KCkKCiAgICBkZWYgYmFja3VwX3Nlc3Npb24oc2VsZik6CiAg
ICAgICAgIiIiR3VhcmQgYWdhaW5zdCAwLWJ5dGUgc2Vzc2lvbi5kYXQgdHJ1bmNhdGlvbiBmcm9tIHNhdmUtc2Vzc2lvbi1pbnRl
cnZhbD0yLiIiIgogICAgICAgIHRyeToKICAgICAgICAgICAgaWYgbm90IG9zLnBhdGguZXhpc3RzKFNFU1NJT05fRklMRSk6CiAg
ICAgICAgICAgICAgICByZXR1cm4KICAgICAgICAgICAgc3QgPSBvcy5zdGF0KFNFU1NJT05fRklMRSkKICAgICAgICAgICAgaWYg
c3Quc3Rfc2l6ZSA8PSAwOgogICAgICAgICAgICAgICAgcmV0dXJuCiAgICAgICAgICAgIHNpZyA9IChzdC5zdF9zaXplLCBpbnQo
c3Quc3RfbXRpbWUpKQogICAgICAgICAgICBpZiBzaWcgPT0gZ2V0YXR0cihzZWxmLCAnX2xhc3Rfc2Vzc2lvbl9zaWcnLCBOb25l
KToKICAgICAgICAgICAgICAgIHJldHVybgogICAgICAgICAgICB0bXAgPSBTRVNTSU9OX0JBSyArICcudG1wJwogICAgICAgICAg
ICB3aXRoIG9wZW4oU0VTU0lPTl9GSUxFLCAncmInKSBhcyBzcmMsIG9wZW4odG1wLCAnd2InKSBhcyBkc3Q6CiAgICAgICAgICAg
ICAgICBkc3Qud3JpdGUoc3JjLnJlYWQoKSkKICAgICAgICAgICAgb3MucmVwbGFjZSh0bXAsIFNFU1NJT05fQkFLKQogICAgICAg
ICAgICBzZWxmLl9sYXN0X3Nlc3Npb25fc2lnID0gc2lnCiAgICAgICAgZXhjZXB0IE9TRXJyb3I6CiAgICAgICAgICAgIHBhc3MK
CiAgICAjIC0tLS0tLS0tLS0tLS0tLS0gbWFpbiBsb29wIC0tLS0tLS0tLS0tLS0tLS0KICAgIGRlZiB0aWNrKHNlbGYpOgogICAg
ICAgIG5vdyA9IHRpbWUudGltZSgpCiAgICAgICAgcHJldl90aWNrID0gZ2V0YXR0cihzZWxmLCAnbGFzdF90aWNrJywgbm93KQog
ICAgICAgIHNlbGYubGFzdF90aWNrID0gbm93CiAgICAgICAgaWYgbm93IC0gcHJldl90aWNrID4gMjU6CiAgICAgICAgICAgIGxv
Zy5pbmZvKGYnU3lzdGVtIHdha2UgZGV0ZWN0ZWQgKGdhcCB7aW50KG5vdyAtIHByZXZfdGljayl9cykgLSByZXNldHRpbmcgbmV0
d29yayBiYXNlbGluZXMgJiBjaGVja2luZyB0YXNrcycpCiAgICAgICAgICAgIHNlbGYubmljLnByZXYgPSBOb25lCiAgICAgICAg
ICAgIHNlbGYucHJvYmUucmVzZXQoKQogICAgICAgICAgICBzZWxmLm9ubGluZV9zaW5jZSA9IG5vdwogICAgICAgICAgICBzZWxm
LnRfcmVjb3ZlciA9IDAKICAgICAgICAgICAgc2VsZi50X2dsb2JhbCA9IDAKCiAgICAgICAgb25saW5lLCBfLCBfID0gc2VsZi5w
cm9iZS5zbmFwc2hvdCgpCiAgICAgICAgaWYgb25saW5lICE9IHNlbGYud2FzX29ubGluZToKICAgICAgICAgICAgc2VsZi53YXNf
b25saW5lID0gb25saW5lCiAgICAgICAgICAgIGlmIG9ubGluZToKICAgICAgICAgICAgICAgIHNlbGYub25saW5lX3NpbmNlID0g
bm93CiAgICAgICAgICAgICAgICBzZWxmLnRfcmVjb3ZlciA9IDAgICMgcmVjb3ZlciBpbW1lZGlhdGVseQogICAgICAgICAgICAg
ICAgbG9nLmluZm8oJ05ldHdvcmsgaXMgYmFjayBPTkxJTkUgLSByZWNvdmVyaW5nIGRvd25sb2FkcycpCiAgICAgICAgICAgIGVs
c2U6CiAgICAgICAgICAgICAgICBsb2cud2FybmluZygnTmV0d29yayB3ZW50IE9GRkxJTkUgLSBkb3dubG9hZHMgd2lsbCByZXN1
bWUgYXV0b21hdGljYWxseSB3aGVuIGl0IHJldHVybnMnKQogICAgICAgIHNlbGYubWF5YmVfcmVmcmVzaF90cmFja2Vycyhub3cs
IG9ubGluZSkKCiAgICAgICAgdHJ5OgogICAgICAgICAgICBpZiBub3Qgc2VsZi5kYWVtb25fb2sgb3Igbm93IC0gc2VsZi50X2ds
b2JhbCA+IDMwOgogICAgICAgICAgICAgICAgc2VsZi5zeW5jX2dsb2JhbF9vcHRpb25zKCkKICAgICAgICAgICAgICAgIHNlbGYu
YmFja3VwX3Nlc3Npb24oKQogICAgICAgICAgICAgICAgc2VsZi50X2dsb2JhbCA9IG5vdwogICAgICAgICAgICAgICAgaWYgbm90
IHNlbGYuZGFlbW9uX29rOgogICAgICAgICAgICAgICAgICAgIGxvZy5pbmZvKGYnQ29ubmVjdGVkIHRvIERvd25sb2FkIFN0dWRp
byBkYWVtb24gb24gcG9ydCB7c2VsZi5kLnBvcnR9JykKICAgICAgICAgICAgICAgIHNlbGYuZGFlbW9uX29rID0gVHJ1ZQogICAg
ICAgICAgICBzdGF0ID0gc2VsZi5kLmNhbGwoJ2RzLmdldEdsb2JhbFN0YXQnKQogICAgICAgIGV4Y2VwdCBFeGNlcHRpb24gYXMg
ZToKICAgICAgICAgICAgaWYgc2VsZi5kYWVtb25fb2s6CiAgICAgICAgICAgICAgICBsb2cuaW5mbyhmJ0RhZW1vbiBub3QgcmVh
Y2hhYmxlICh7ZX0pOyB3YWl0aW5nIGZvciBEb3dubG9hZCBTdHVkaW8uLi4nKQogICAgICAgICAgICBzZWxmLmRhZW1vbl9vayA9
IEZhbHNlCiAgICAgICAgICAgIHNlbGYuZC5yZWZyZXNoKCkKICAgICAgICAgICAgc2VsZi5vcmlnX3VwbG9hZCA9IE5vbmUKICAg
ICAgICAgICAgc2VsZi5wcm9iZS5pbnRlcnZhbCA9IDE1LjAKICAgICAgICAgICAgaWYgc2VsZi5rZWVwX2F3YWtlOgogICAgICAg
ICAgICAgICAgc2V0X2tlZXBfYXdha2UoRmFsc2UpCiAgICAgICAgICAgICAgICBzZWxmLmtlZXBfYXdha2UgPSBGYWxzZQogICAg
ICAgICAgICByZXR1cm4gNS4wCgogICAgICAgIG5fYWN0aXZlID0gaW50KHN0YXQuZ2V0KCdudW1BY3RpdmUnLCAwKSkKICAgICAg
ICBuX3dhaXRpbmcgPSBpbnQoc3RhdC5nZXQoJ251bVdhaXRpbmcnLCAwKSkKICAgICAgICBidXN5ID0gbl9hY3RpdmUgPiAwCiAg
ICAgICAgc2VsZi5wcm9iZS5pbnRlcnZhbCA9IDIuMCBpZiBidXN5IGVsc2UgMTUuMAogICAgICAgIGlmIGJ1c3kgIT0gc2VsZi5r
ZWVwX2F3YWtlOgogICAgICAgICAgICBzZXRfa2VlcF9hd2FrZShidXN5KQogICAgICAgICAgICBzZWxmLmtlZXBfYXdha2UgPSBi
dXN5CgogICAgICAgIGlmIGJ1c3k6CiAgICAgICAgICAgIHNlbGYubWFuYWdlX2JhbmR3aWR0aChub3csIHN0YXQpCiAgICAgICAg
ICAgIGlmIG5vdyAtIHNlbGYudF90YXNrcyA+IDU6CiAgICAgICAgICAgICAgICBzZWxmLnRfdGFza3MgPSBub3cKICAgICAgICAg
ICAgICAgIHNlbGYuc2Nhbl90YXNrcyhub3csIG9ubGluZSkKICAgICAgICBlbHNlOgogICAgICAgICAgICBpZiBzZWxmLmN0bC5t
b2RlICE9ICdGVUxMJyBvciBzZWxmLmFwcGxpZWRfZGwgbm90IGluICgwLCBzZWxmLm1hbnVhbF9kbF9jYXApOgogICAgICAgICAg
ICAgICAgc2VsZi5jdGwubW9kZSwgc2VsZi5jdGwubGltaXQsIHNlbGYuY3RsLmxhc3Rfc2lnbmFsID0gJ0ZVTEwnLCAwLCAtMWU5
CiAgICAgICAgICAgIHNlbGYuYXBwbHlfbGltaXRzKDAsIHNlbGYub3JpZ191cGxvYWQgb3IgMCkKCiAgICAgICAgaWYgb25saW5l
IGFuZCBub3cgLSBzZWxmLnRfcmVjb3ZlciA+IDE1IGFuZCBpbnQoc3RhdC5nZXQoJ251bVN0b3BwZWQnLCAwKSkgPiAwOgogICAg
ICAgICAgICBzZWxmLnRfcmVjb3ZlciA9IG5vdwogICAgICAgICAgICBzZWxmLnJlY292ZXJfZmFpbGVkKCkKICAgICAgICByZXR1
cm4gMS4wIGlmIChidXN5IG9yIG5fd2FpdGluZyA+IDApIGVsc2UgMy4wCgogICAgZGVmIHJ1bihzZWxmKToKICAgICAgICBsb2cu
aW5mbygnPScgKiA2MCkKICAgICAgICBsb2cuaW5mbygnRG93bmxvYWQgU3R1ZGlvIENvbXBhbmlvbiB2MiBzdGFydGVkIChyZWxp
YWJpbGl0eSArIHNtYXJ0IGJhbmR3aWR0aCArIHRyYWNrZXJzKScpCiAgICAgICAgbG9nLmluZm8oJz0nICogNjApCiAgICAgICAg
c2VsZi5wcm9iZS5zdGFydCgpCiAgICAgICAgd2hpbGUgVHJ1ZToKICAgICAgICAgICAgdHJ5OgogICAgICAgICAgICAgICAgZGVs
YXkgPSBzZWxmLnRpY2soKQogICAgICAgICAgICBleGNlcHQgRXhjZXB0aW9uIGFzIGU6CiAgICAgICAgICAgICAgICBsb2cuZXJy
b3IoZidNYWluIGxvb3AgZXJyb3I6IHtlfScsIGV4Y19pbmZvPVRydWUpCiAgICAgICAgICAgICAgICBkZWxheSA9IDUuMAogICAg
ICAgICAgICB0aW1lLnNsZWVwKGRlbGF5KQoKCiMgLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0t
LS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0KIyBFbnRyeSBwb2ludHMKIyAtLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0t
LS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLQpkZWYgc2luZ2xlX2luc3RhbmNlKCk6CiAgICBo
ID0ga2VybmVsMzIuQ3JlYXRlTXV0ZXhXKE5vbmUsIEZhbHNlLCAnTG9jYWxcXERvd25sb2FkU3R1ZGlvQ29tcGFuaW9uVjInKQog
ICAgaWYgY3R5cGVzLmdldF9sYXN0X2Vycm9yKCkgPT0gMTgzOiAgIyBFUlJPUl9BTFJFQURZX0VYSVNUUwogICAgICAgIHJldHVy
biBOb25lCiAgICByZXR1cm4gaAoKCmRlZiBjbGlfcmVzdG9yZSgpOgogICAgc3QgPSBsb2FkX3N0YXRlKCkKICAgIGQgPSBEYWVt
b24oKQogICAgdHJ5OgogICAgICAgIGRsID0gc3QuZ2V0KCdtYW51YWxfZGxfY2FwJykgb3IgMAogICAgICAgIHVsID0gc3QuZ2V0
KCdvcmlnX3VwbG9hZCcpCiAgICAgICAgb3B0cyA9IHsnbWF4LW92ZXJhbGwtZG93bmxvYWQtbGltaXQnOiBzdHIoaW50KGRsKSl9
CiAgICAgICAgaWYgdWwgaXMgbm90IE5vbmU6CiAgICAgICAgICAgIG9wdHNbJ21heC1vdmVyYWxsLXVwbG9hZC1saW1pdCddID0g
c3RyKGludCh1bCkpCiAgICAgICAgZC5jYWxsKCdkcy5jaGFuZ2VHbG9iYWxPcHRpb24nLCBvcHRzKQogICAgICAgIHN0LnVwZGF0
ZSh7J2FwcGxpZWRfZGwnOiBkbCwgJ2FwcGxpZWRfdWwnOiB1bH0pCiAgICAgICAgc2F2ZV9zdGF0ZShzdCkKICAgICAgICBwcmlu
dChmJ1Jlc3RvcmVkIGxpbWl0czogZG93bmxvYWQge2ZtdF9yYXRlKGRsKX0sIHVwbG9hZCB7Zm10X3JhdGUodWwgb3IgMCl9JykK
ICAgICAgICBsb2cuaW5mbyhmJ0xpbWl0cyByZXN0b3JlZCB2aWEgLS1yZXN0b3JlOiBkb3dubG9hZCB7Zm10X3JhdGUoZGwpfSwg
dXBsb2FkIHtmbXRfcmF0ZSh1bCBvciAwKX0nKQogICAgZXhjZXB0IEV4Y2VwdGlvbiBhcyBlOgogICAgICAgIHByaW50KGYnRGFl
bW9uIG5vdCByZWFjaGFibGUsIG5vdGhpbmcgdG8gcmVzdG9yZSAoe2V9KScpCgoKZGVmIGNsaV9zdGF0dXMoKToKICAgIGQgPSBE
YWVtb24oKQogICAgZyA9IGQuY2FsbCgnZHMuZ2V0R2xvYmFsT3B0aW9uJykKICAgIHMgPSBkLmNhbGwoJ2RzLmdldEdsb2JhbFN0
YXQnKQogICAgZm9yIGsgaW4gbGlzdChSRUxJQUJJTElUWV9PUFRJT05TKSArIFsnbWF4LW92ZXJhbGwtZG93bmxvYWQtbGltaXQn
LCAnbWF4LW92ZXJhbGwtdXBsb2FkLWxpbWl0J106CiAgICAgICAgcHJpbnQoZid7azozMn0ge2cuZ2V0KGspfScpCiAgICBwcmlu
dCgnc3RhdCcsIHMpCiAgICBwcmludCgnc3RhdGUnLCBsb2FkX3N0YXRlKCkpCgoKaWYgX19uYW1lX18gPT0gJ19fbWFpbl9fJzoK
ICAgIGlmICctLXJlc3RvcmUnIGluIHN5cy5hcmd2OgogICAgICAgIGNsaV9yZXN0b3JlKCkKICAgICAgICBzeXMuZXhpdCgwKQog
ICAgaWYgJy0tc3RhdHVzJyBpbiBzeXMuYXJndjoKICAgICAgICBjbGlfc3RhdHVzKCkKICAgICAgICBzeXMuZXhpdCgwKQogICAg
X211dGV4ID0gc2luZ2xlX2luc3RhbmNlKCkKICAgIGlmIF9tdXRleCBpcyBOb25lOgogICAgICAgIGxvZy5pbmZvKCdBbm90aGVy
IENvbXBhbmlvbiBpbnN0YW5jZSBpcyBhbHJlYWR5IHJ1bm5pbmc7IGV4aXRpbmcuJykKICAgICAgICBzeXMuZXhpdCgwKQogICAg
Q29tcGFuaW9uKCkucnVuKCkK
'@

$WifiTuneB64 = @'
IyBQZXJtYW5lbnQgV2ktRmkgdHVuaW5nIGZvciBJbnRlbCBXaS1GaSA3IEJFMjAwIChOZXR3YXcxNikuCiMgQXBwbGllcyBkcml2
ZXIgKyBwb3dlciBzZXR0aW5ncyAoc3RvcmVkIHBlcnNpc3RlbnRseSBpbiBSZWdpc3RyeS9Qb3dlciBQbGFuKQojIEFORCByZWdp
c3RlcnMgYSBTWVNURU0gU2NoZWR1bGVkIFRhc2sgKCJEb3dubG9hZFN0dWRpb19XaUZpX1R1bmluZyIpIGF0IHN0YXJ0dXAKIyBz
byBXaW5kb3dzL0ludGVsIGRyaXZlciB1cGRhdGVzIGNhbiBuZXZlciBzaWxlbnRseSByZXZlcnQgdGhlbS4KIwojIFVzYWdlIChB
ZG1pbmlzdHJhdG9yKToKIyAgIHBvd2Vyc2hlbGwgLUV4ZWN1dGlvblBvbGljeSBCeXBhc3MgLUZpbGUgIlR1bmVfV2lGaV9BZG1p
bi5wczEiICAgICAgICAgICAjIGFwcGx5ICsgaW5zdGFsbCBzdGFydHVwIHRhc2sKIyAgIHBvd2Vyc2hlbGwgLUV4ZWN1dGlvblBv
bGljeSBCeXBhc3MgLUZpbGUgIlR1bmVfV2lGaV9BZG1pbi5wczEiIC1BcHBseU9ubHkKIyAgIHBvd2Vyc2hlbGwgLUV4ZWN1dGlv
blBvbGljeSBCeXBhc3MgLUZpbGUgIlR1bmVfV2lGaV9BZG1pbi5wczEiIC1Vbmluc3RhbGwKcGFyYW0oCiAgICBbc3dpdGNoXSRB
cHBseU9ubHksCiAgICBbc3dpdGNoXSRVbmluc3RhbGwKKQoKJEVycm9yQWN0aW9uUHJlZmVyZW5jZSA9ICdDb250aW51ZScKJG5p
YyA9ICdXaS1GaScKJHRhc2tOYW1lID0gJ0Rvd25sb2FkU3R1ZGlvX1dpRmlfVHVuaW5nJwokc2NyaXB0UGF0aCA9ICRNeUludm9j
YXRpb24uTXlDb21tYW5kLlBhdGgKJGxvZ1BhdGggPSBKb2luLVBhdGggKFNwbGl0LVBhdGggKFNwbGl0LVBhdGggJHNjcmlwdFBh
dGggLVBhcmVudCkgLVBhcmVudCkgJ2RhdGFcd2lmaV90dW5pbmcubG9nJwoKZnVuY3Rpb24gV3JpdGUtTG9nKCRtc2csICRjb2xv
ciA9ICdXaGl0ZScpIHsKICAgICRsaW5lID0gIiQoR2V0LURhdGUgLUZvcm1hdCAneXl5eS1NTS1kZCBISDptbTpzcycpICRtc2ci
CiAgICB0cnkgeyBBZGQtQ29udGVudCAtUGF0aCAkbG9nUGF0aCAtVmFsdWUgJGxpbmUgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29u
dGludWUgfSBjYXRjaCB7fQogICAgaWYgKC1ub3QgJEFwcGx5T25seSkgeyBXcml0ZS1Ib3N0ICRtc2cgLUZvcmVncm91bmRDb2xv
ciAkY29sb3IgfQp9CgppZiAoLW5vdCAoW1NlY3VyaXR5LlByaW5jaXBhbC5XaW5kb3dzUHJpbmNpcGFsXVtTZWN1cml0eS5Qcmlu
Y2lwYWwuV2luZG93c0lkZW50aXR5XTo6R2V0Q3VycmVudCgpKS5Jc0luUm9sZShbU2VjdXJpdHkuUHJpbmNpcGFsLldpbmRvd3NC
dWlsdEluUm9sZV06OkFkbWluaXN0cmF0b3IpKSB7CiAgICBXcml0ZS1Ib3N0ICdSZXF1ZXN0aW5nIEFkbWluaXN0cmF0b3IgcHJp
dmlsZWdlcyAoVUFDKS4uLicgLUZvcmVncm91bmRDb2xvciBZZWxsb3cKICAgICRhcmdMaXN0ID0gQCgnLU5vUHJvZmlsZScsICct
RXhlY3V0aW9uUG9saWN5JywgJ0J5cGFzcycsICctRmlsZScsICJgIiRzY3JpcHRQYXRoYCIiKQogICAgaWYgKCRBcHBseU9ubHkp
IHsgJGFyZ0xpc3QgKz0gJy1BcHBseU9ubHknIH0KICAgIGlmICgkVW5pbnN0YWxsKSB7ICRhcmdMaXN0ICs9ICctVW5pbnN0YWxs
JyB9CiAgICBTdGFydC1Qcm9jZXNzIHBvd2Vyc2hlbGwuZXhlIC1WZXJiIFJ1bkFzIC1Bcmd1bWVudExpc3QgJGFyZ0xpc3QKICAg
IGV4aXQgMAp9CgppZiAoJFVuaW5zdGFsbCkgewogICAgVW5yZWdpc3Rlci1TY2hlZHVsZWRUYXNrIC1UYXNrTmFtZSAkdGFza05h
bWUgLUNvbmZpcm06JGZhbHNlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICBXcml0ZS1Mb2cgIlJlbW92ZWQgc2No
ZWR1bGVkIHRhc2sgJyR0YXNrTmFtZScuIiAnWWVsbG93JwogICAgZXhpdCAwCn0KCiRzY3JpcHQ6YWRhcHRlckNoYW5nZWQgPSAk
ZmFsc2UKCmZ1bmN0aW9uIFNldC1BZHYoJG5hbWUsICR2YWx1ZSkgewogICAgJHAgPSBHZXQtTmV0QWRhcHRlckFkdmFuY2VkUHJv
cGVydHkgLU5hbWUgJG5pYyAtRGlzcGxheU5hbWUgJG5hbWUgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUKICAgIGlmICgt
bm90ICRwKSB7IFdyaXRlLUxvZyAic2tpcCAgJG5hbWUgKG5vdCBwcmVzZW50KSIgJ0RhcmtHcmF5JzsgcmV0dXJuIH0KICAgICRt
YXRjaCA9ICRwLlZhbGlkRGlzcGxheVZhbHVlcyB8IFdoZXJlLU9iamVjdCB7ICRfIC1saWtlICIqJHZhbHVlKiIgfSB8IFNlbGVj
dC1PYmplY3QgLUZpcnN0IDEKICAgIGlmICgtbm90ICRtYXRjaCkgeyBXcml0ZS1Mb2cgInNraXAgICRuYW1lIChubyB2YWx1ZSBs
aWtlICckdmFsdWUnKSIgJ0RhcmtHcmF5JzsgcmV0dXJuIH0KICAgIGlmICgkcC5EaXNwbGF5VmFsdWUgLWVxICRtYXRjaCkgeyBX
cml0ZS1Mb2cgIm9rICAgICRuYW1lID0gJG1hdGNoIiAnR3JheSc7IHJldHVybiB9CiAgICBTZXQtTmV0QWRhcHRlckFkdmFuY2Vk
UHJvcGVydHkgLU5hbWUgJG5pYyAtRGlzcGxheU5hbWUgJG5hbWUgLURpc3BsYXlWYWx1ZSAkbWF0Y2ggLU5vUmVzdGFydAogICAg
JHNjcmlwdDphZGFwdGVyQ2hhbmdlZCA9ICR0cnVlCiAgICBXcml0ZS1Mb2cgInNldCAgICRuYW1lIDogJCgkcC5EaXNwbGF5VmFs
dWUpIC0+ICRtYXRjaCIgJ0dyZWVuJwp9CgojIDEuIEFkYXB0ZXIgQWR2YW5jZWQgUHJvcGVydGllcyAocGVyc2lzdGVudCBpbiBy
ZWdpc3RyeSwgcmUtY2hlY2tlZCBldmVyeSBib290KQpTZXQtQWR2ICdNSU1PIFBvd2VyIFNhdmUgTW9kZScgJ05vIFNNUFMnClNl
dC1BZHYgJ1JvYW1pbmcgQWdncmVzc2l2ZW5lc3MnICdMb3dlc3QnCgojIDIuIFdpbmRvd3MgUG93ZXIgUGxhbjogV2lyZWxlc3Mg
QWRhcHRlciBTZXR0aW5ncyAtPiBNYXhpbXVtIFBlcmZvcm1hbmNlIChBQyArIERDKQpwb3dlcmNmZyAvc2V0ZGN2YWx1ZWluZGV4
IFNDSEVNRV9DVVJSRU5UIDE5Y2JiOGZhLTUyNzktNDUwZS05ZmFjLThhM2Q1ZmVkZDBjMSAxMmJiZWJlNi01OGQ2LTQ2MzYtOTVi
Yi0zMjE3ZWY4NjdjMWEgMCB8IE91dC1OdWxsCnBvd2VyY2ZnIC9zZXRhY3ZhbHVlaW5kZXggU0NIRU1FX0NVUlJFTlQgMTljYmI4
ZmEtNTI3OS00NTBlLTlmYWMtOGEzZDVmZWRkMGMxIDEyYmJlYmU2LTU4ZDYtNDYzNi05NWJiLTMyMTdlZjg2N2MxYSAwIHwgT3V0
LU51bGwKcG93ZXJjZmcgL3NldGFjdGl2ZSBTQ0hFTUVfQ1VSUkVOVCB8IE91dC1OdWxsCldyaXRlLUxvZyAnb2sgICAgV2lyZWxl
c3MgQWRhcHRlciBQb3dlciBTYXZpbmcgPSBNYXhpbXVtIFBlcmZvcm1hbmNlIChBQyAmIERDKScgJ0dyZWVuJwoKIyAzLiBVc2Ug
Q2xvdWRmbGFyZS9Hb29nbGUgRE5TIG9uIFdpLUZpIHNvIElTUCBOZXRQcm90ZWN0IChyZWRpcmVjdC5uZXRwcm90ZWN0LmJnKQoj
ICAgIGNhbm5vdCBoaWphY2sgYXBpcy5kc3R1ZGlvLmFwcCAvIGRvd25sb2Fkc3R1ZGlvLm5ldCAvIGRodC5kc3R1ZGlvLmFwcAok
ZGVzaXJlZERucyA9IEAoJzEuMS4xLjEnLCAnMS4wLjAuMScsICc4LjguOC44JykKJGN1ckRucyA9IChHZXQtRG5zQ2xpZW50U2Vy
dmVyQWRkcmVzcyAtSW50ZXJmYWNlQWxpYXMgJG5pYyAtQWRkcmVzc0ZhbWlseSBJUHY0IC1FcnJvckFjdGlvbiBTaWxlbnRseUNv
bnRpbnVlKS5TZXJ2ZXJBZGRyZXNzZXMKaWYgKCgkY3VyRG5zIC1qb2luICcsJykgLW5lICgkZGVzaXJlZERucyAtam9pbiAnLCcp
KSB7CiAgICBTZXQtRG5zQ2xpZW50U2VydmVyQWRkcmVzcyAtSW50ZXJmYWNlQWxpYXMgJG5pYyAtU2VydmVyQWRkcmVzc2VzICRk
ZXNpcmVkRG5zCiAgICBDbGVhci1EbnNDbGllbnRDYWNoZSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZQogICAgV3JpdGUt
TG9nICJzZXQgICBXaS1GaSBETlMgOiAkKCRjdXJEbnMgLWpvaW4gJywnKSAtPiAkKCRkZXNpcmVkRG5zIC1qb2luICcsJykiICdH
cmVlbicKfSBlbHNlIHsKICAgIFdyaXRlLUxvZyAib2sgICAgV2ktRmkgRE5TID0gJCgkY3VyRG5zIC1qb2luICcsJykiICdHcmF5
Jwp9CgojIDQuIERpc2FibGUgIkFsbG93IHRoZSBjb21wdXRlciB0byB0dXJuIG9mZiB0aGlzIGRldmljZSB0byBzYXZlIHBvd2Vy
IiBvbiBXaS1GaSBOSUMKJGFkYXB0ZXIgPSBHZXQtTmV0QWRhcHRlciAtTmFtZSAkbmljIC1FcnJvckFjdGlvbiBTaWxlbnRseUNv
bnRpbnVlCmlmICgkYWRhcHRlcikgewogICAgJHBucCA9ICRhZGFwdGVyLlBuUERldmljZUlECiAgICBHZXQtQ2ltSW5zdGFuY2Ug
LU5hbWVzcGFjZSByb290XHdtaSAtQ2xhc3NOYW1lIE1TUG93ZXJfRGV2aWNlRW5hYmxlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNv
bnRpbnVlIHwKICAgICAgICBXaGVyZS1PYmplY3QgeyAkXy5JbnN0YW5jZU5hbWUgLWxpa2UgIiRwbnAqIiAtYW5kICRfLkVuYWJs
ZSB9IHwgRm9yRWFjaC1PYmplY3QgewogICAgICAgICAgICBTZXQtQ2ltSW5zdGFuY2UgLUlucHV0T2JqZWN0ICRfIC1Qcm9wZXJ0
eSBAeyBFbmFibGUgPSAkZmFsc2UgfSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZQogICAgICAgICAgICAkc2NyaXB0OmFk
YXB0ZXJDaGFuZ2VkID0gJHRydWUKICAgICAgICAgICAgV3JpdGUtTG9nICJzZXQgICBBbGxvd0NvbXB1dGVyVG9UdXJuT2ZmRGV2
aWNlIC0+IEZhbHNlICgkcG5wKSIgJ0dyZWVuJwogICAgICAgIH0KfQoKIyBPbmx5IHJlc3RhcnQgV2ktRmkgaWYgYW4gYWRhcHRl
ciBzZXR0aW5nIGFjdHVhbGx5IGNoYW5nZWQgKGF2b2lkcyBkcm9wcGluZyBXaS1GaSBvbiBub3JtYWwgYm9vdHMpCmlmICgkc2Ny
aXB0OmFkYXB0ZXJDaGFuZ2VkKSB7CiAgICBXcml0ZS1Mb2cgJ1Jlc3RhcnRpbmcgV2ktRmkgYWRhcHRlciB0byBhcHBseSBjaGFu
Z2VzIChhIGZldyBzZWNvbmRzIG9mZmxpbmUpLi4uJyAnWWVsbG93JwogICAgUmVzdGFydC1OZXRBZGFwdGVyIC1OYW1lICRuaWMK
ICAgIFdyaXRlLUxvZyAnV2ktRmkgYWRhcHRlciByZXN0YXJ0ZWQuJyAnR3JlZW4nCn0gZWxzZSB7CiAgICBXcml0ZS1Mb2cgJ0Fs
bCBXaS1GaSBhZGFwdGVyIHNldHRpbmdzIGFscmVhZHkgb3B0aW1hbDsgbm8gcmVzdGFydCBuZWVkZWQuJyAnR3JheScKfQoKIyA0
LiBSZWdpc3RlciBwZXJtYW5lbnQgU2NoZWR1bGVkIFRhc2sgKHJ1bnMgYXMgU1lTVEVNIGF0IGV2ZXJ5IHN0YXJ0dXApCmlmICgt
bm90ICRBcHBseU9ubHkpIHsKICAgICRhY3Rpb24gPSBOZXctU2NoZWR1bGVkVGFza0FjdGlvbiAtRXhlY3V0ZSAncG93ZXJzaGVs
bC5leGUnIGAKICAgICAgICAtQXJndW1lbnQgIi1Ob1Byb2ZpbGUgLVdpbmRvd1N0eWxlIEhpZGRlbiAtRXhlY3V0aW9uUG9saWN5
IEJ5cGFzcyAtRmlsZSBgIiRzY3JpcHRQYXRoYCIgLUFwcGx5T25seSIKICAgICR0cmlnZ2VyID0gTmV3LVNjaGVkdWxlZFRhc2tU
cmlnZ2VyIC1BdFN0YXJ0dXAKICAgICRwcmluY2lwYWwgPSBOZXctU2NoZWR1bGVkVGFza1ByaW5jaXBhbCAtVXNlcklkICdTWVNU
RU0nIC1Mb2dvblR5cGUgU2VydmljZUFjY291bnQgLVJ1bkxldmVsIEhpZ2hlc3QKICAgICRzZXR0aW5ncyA9IE5ldy1TY2hlZHVs
ZWRUYXNrU2V0dGluZ3NTZXQgLUFsbG93U3RhcnRJZk9uQmF0dGVyaWVzIC1Eb250U3RvcElmR29pbmdPbkJhdHRlcmllcyAtU3Rh
cnRXaGVuQXZhaWxhYmxlCiAgICBSZWdpc3Rlci1TY2hlZHVsZWRUYXNrIC1UYXNrTmFtZSAkdGFza05hbWUgLUFjdGlvbiAkYWN0
aW9uIC1UcmlnZ2VyICR0cmlnZ2VyIC1QcmluY2lwYWwgJHByaW5jaXBhbCAtU2V0dGluZ3MgJHNldHRpbmdzIC1Gb3JjZSB8IE91
dC1OdWxsCiAgICBXcml0ZS1Mb2cgIkluc3RhbGxlZCBwZXJtYW5lbnQgc3RhcnR1cCB0YXNrICckdGFza05hbWUnIChTWVNURU0s
IEhpZ2hlc3QpLiIgJ0N5YW4nCiAgICBXcml0ZS1Ib3N0ICcnCiAgICBXcml0ZS1Ib3N0ICdQZXJtYW5lbnQgV2ktRmkgdHVuaW5n
IGlzIGFjdGl2ZSBhbmQgd2lsbCBhdXRvbWF0aWNhbGx5IHJlLXZlcmlmeSBvbiBldmVyeSBib290LicgLUZvcmVncm91bmRDb2xv
ciBDeWFuCiAgICBTdGFydC1TbGVlcCAtU2Vjb25kcyAzCn0K
'@

New-Item -ItemType Directory -Path $optDir, $dataDir -Force | Out-Null

# --- Step 1: Stop running companion (and app if installing/updating) ---
Write-Host ''
Write-Host '[1/5] Stopping running companion...' -ForegroundColor Cyan
Get-CimInstance Win32_Process -Filter "Name like 'python%'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -match 'tracker_optimizer\.py' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
if (Test-Path $compDest) {
    & $pyInfo.Py $compDest --restore 2>$null | Out-Null
}

$wasRunningGui = [bool](Get-Process -Name 'dstudio-gui' -ErrorAction SilentlyContinue)

if ($mode -eq 'InstallAndPatch') {
    Write-Host "[2/5] Running Download Studio installer: $resolvedSetup" -ForegroundColor Cyan
    foreach ($proc in @('dstudio-gui', 'dstudio', 'QtWebEngineProcess')) {
        Get-Process -Name $proc -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    }
    Start-Sleep -Seconds 1
    if ($Silent) {
        $p = Start-Process -FilePath $resolvedSetup -ArgumentList '/S' -Wait -PassThru
    } else {
        $p = Start-Process -FilePath $resolvedSetup -Wait -PassThru
    }
    Write-Host "Installer finished (exit code: $($p.ExitCode))." -ForegroundColor Green
    if ($p.ExitCode -ne 0) {
        Write-Host 'WARNING: Installer returned non-zero exit code; continuing with patch...' -ForegroundColor Yellow
    }
    $installDir = Find-InstallDir
} else {
    Write-Host '[2/5] Patch-Only mode: skipping installer.' -ForegroundColor Gray
}

# --- Step 2: Deploy Companion v2 & helper scripts ---
Write-Host '[3/5] Deploying Companion v2 & startup hooks...' -ForegroundColor Cyan
if (Test-Path $compDest) {
    Copy-Item $compDest (Join-Path $optDir 'tracker_optimizer.prev.bak.py') -Force -ErrorAction SilentlyContinue
}
[System.IO.File]::WriteAllBytes($compDest, [Convert]::FromBase64String(($CompanionB64 -replace '\s','')))

$wifiDest = Join-Path $optDir 'Tune_WiFi_Admin.ps1'
[System.IO.File]::WriteAllBytes($wifiDest, [Convert]::FromBase64String(($WifiTuneB64 -replace '\s','')))

$startBat = @"
@echo off
echo Starting Download Studio Companion v2 in background...
start "" "$($pyInfo.Pyw)" "$compDest"
echo Started successfully!
timeout /t 2 >nul
"@
Set-Content -Path (Join-Path $optDir 'Start_Optimizer.bat') -Value $startBat -Encoding ASCII

$stopBat = @"
@echo off
echo Stopping Download Studio Companion...
powershell -NoProfile -Command "Get-CimInstance Win32_Process | Where-Object { `$_.CommandLine -match 'tracker_optimizer\.py' } | ForEach-Object { Stop-Process -Id `$_.ProcessId -Force }"
echo Restoring Download Studio speed limits...
"$($pyInfo.Py)" "$compDest" --restore
echo Companion stopped.
timeout /t 2 >nul
"@
Set-Content -Path (Join-Path $optDir 'Stop_Optimizer.bat') -Value $stopBat -Encoding ASCII

$wifiBat = @"
@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "$wifiDest"
"@
Set-Content -Path (Join-Path $optDir 'Install_Permanent_WiFi_Tuning.bat') -Value $wifiBat -Encoding ASCII

$vbs = @"
Set WshShell = CreateObject("WScript.Shell")
WshShell.Run """$($pyInfo.Pyw)"" ""$compDest""", 0, False
"@
if (Test-Path $startupDir) {
    Set-Content -Path (Join-Path $startupDir 'DownloadStudio_Optimizer.vbs') -Value $vbs -Encoding ASCII
}

# Mirror patcher + unpatcher into Download Studio install folder so it can be run from there anytime
if (Test-Path $installDir) {
    $mirrorPs1 = Join-Path $installDir 'DownloadStudio_Patcher.ps1'
    $mirrorBat = Join-Path $installDir 'DownloadStudio_Patcher.bat'
    $mirrorUnp = Join-Path $installDir 'DownloadStudio_Unpatch.bat'
    if ($scriptPath -ne $mirrorPs1) {
        Copy-Item $scriptPath $mirrorPs1 -Force -ErrorAction SilentlyContinue
    }
    $launcherBat = "@echo off`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"%~dp0DownloadStudio_Patcher.ps1`" %*`r`n"
    $unpatchBat  = "@echo off`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"%~dp0DownloadStudio_Patcher.ps1`" -Unpatch %*`r`n"
    Set-Content -Path $mirrorBat -Value $launcherBat -Encoding ASCII -ErrorAction SilentlyContinue
    Set-Content -Path $mirrorUnp -Value $unpatchBat -Encoding ASCII -ErrorAction SilentlyContinue
    Write-Host "Mirrored patcher & unpatcher into: $installDir" -ForegroundColor Gray
}

# --- Step 3: Apply Permanent Wi-Fi & DNS Tuning ---
if (-not $SkipWifiTuning) {
    Write-Host '[4/5] Applying permanent Wi-Fi & Cloudflare DNS tuning...' -ForegroundColor Cyan
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wifiDest
} else {
    Write-Host '[4/5] Skipped Wi-Fi/DNS tuning (-SkipWifiTuning).' -ForegroundColor Gray
}

# --- Step 4: Start Companion v2 (and Download Studio if updated) ---
Write-Host '[5/5] Launching Companion v2...' -ForegroundColor Cyan
Start-Process -FilePath $pyInfo.Pyw -ArgumentList "`"$compDest`""
Start-Sleep -Seconds 2

$guiExe = Join-Path $installDir 'dstudio-gui.exe'
if (($mode -eq 'InstallAndPatch' -or $wasRunningGui) -and (Test-Path $guiExe) -and -not (Get-Process -Name 'dstudio-gui' -ErrorAction SilentlyContinue)) {
    Write-Host 'Launching Download Studio...' -ForegroundColor Cyan
    Start-Process -FilePath $guiExe
}

Write-Host ''
Write-Host '====================================================================' -ForegroundColor Green
Write-Host '  Patch complete! Download Studio is ready.                         ' -ForegroundColor Green
Write-Host '====================================================================' -ForegroundColor Green
Start-Sleep -Seconds 3
