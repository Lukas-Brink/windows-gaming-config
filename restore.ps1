<#
.SYNOPSIS
    Modular Windows 11 Gaming & Low-Latency Fresh-Install Restore Kit.
.DESCRIPTION
    Core mode applies non-personal, hardware-agnostic Windows, input, network,
    power, MMCSS, timer, debloat, and AMD ADLXPybind optimizations.
    Optional profile flags restore MSI Afterburner, RTSS, EqualizerAPO, PBO2 Tuner,
    and OpenRGB configurations.
#>
[CmdletBinding()]
param(
    # Core execution toggles
    [switch]$InstallApps,
    [switch]$SkipWindowsTuning,
    [switch]$SkipInputNetwork,
    [switch]$SkipAmdAdlx,

    # Optional behavior flags
    [switch]$EnableHAGS,
    [switch]$AllowAppVsync,
    [ValidateSet('None', 'Cloudflare', 'Quad9', 'Google')]
    [string]$DnsProvider = 'None',
    [int]$FpsCap = 138,
    [int]$PboOffset = -30,

    # Optional hardware/config profile restores
    [switch]$IncludeAfterburnerProfile,
    [switch]$ForceAfterburnerGpuProfile,
    [switch]$IncludeRtssProfile,
    [switch]$IncludeEqualizerAPO,
    [switch]$IncludePbo2Tuner,
    [switch]$IncludeOpenRgbMemOff,

    # Convenience preset: installs apps + restores all included hardware/audio profiles
    [switch]$MyFullSetup
)

$ErrorActionPreference = 'Stop'
$kitRoot = $PSScriptRoot
. (Join-Path $kitRoot "core\helpers.ps1")

# Self-elevate via UAC while preserving all arguments
if (-not (Test-IsAdmin)) {
    $forward = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"")
    foreach ($kvp in $PSBoundParameters.GetEnumerator()) {
        if ($kvp.Value -is [switch]) {
            if ($kvp.Value.IsPresent) { $forward += "-$($kvp.Key)" }
        } else {
            $forward += @("-$($kvp.Key)", "`"$($kvp.Value)`"")
        }
    }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $forward -Wait
    exit 0
}

if ($MyFullSetup) {
    $InstallApps               = $true
    $IncludeAfterburnerProfile = $true
    $IncludeRtssProfile        = $true
    $IncludeEqualizerAPO       = $true
    $IncludePbo2Tuner          = $true
    $IncludeOpenRgbMemOff      = $true
}

Write-Host "=====================================================" -ForegroundColor Cyan
Write-Host " Windows 11 Gaming & Low-Latency Restore Kit" -ForegroundColor Cyan
Write-Host "=====================================================" -ForegroundColor Cyan

# Step 1: Apps, runtimes & ADLX venv
if ($InstallApps) {
    & (Join-Path $kitRoot "core\01_apps_and_runtimes.ps1") `
        -IncludeAfterburner:$IncludeAfterburnerProfile `
        -IncludeRtss:$IncludeRtssProfile `
        -IncludeOpenRgb:$IncludeOpenRgbMemOff `
        -IncludeEqualizerApo:$IncludeEqualizerAPO `
        -KitRoot $kitRoot
}

# Step 2: Core Windows tuning
if (-not $SkipWindowsTuning) {
    & (Join-Path $kitRoot "core\02_windows_tuning.ps1") -EnableHAGS:$EnableHAGS
}

# Step 3: Input & Network tuning
if (-not $SkipInputNetwork) {
    & (Join-Path $kitRoot "core\03_input_and_network.ps1") -DnsProvider $DnsProvider
}

# Step 4: AMD Driver + ADLXPybind
if (-not $SkipAmdAdlx) {
    & (Join-Path $kitRoot "core\04_amd_and_adlx.ps1") -AllowAppVsync:$AllowAppVsync -KitRoot $kitRoot
}

# Step 5: Optional Profiles
if ($IncludeAfterburnerProfile) {
    Write-Section "Restoring MSI Afterburner Profile"
    $abProfilesDir = "${env:ProgramFiles(x86)}\MSI Afterburner\Profiles"
    $abExe = "${env:ProgramFiles(x86)}\MSI Afterburner\MSIAfterburner.exe"
    if (Test-Path $abProfilesDir) {
        Copy-Item (Join-Path $kitRoot "profiles\afterburner\MSIAfterburner.cfg") (Join-Path $abProfilesDir "MSIAfterburner.cfg") -Force
        Write-Ok "Restored MSIAfterburner.cfg"

        $gpuCfgName = "VEN_1002&DEV_747E&SUBSYS_53261849&REV_C8&BUS_38&DEV_0&FN_0.cfg"
        $hasMatchingGpu = Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue |
            Where-Object { $_.PNPDeviceID -match 'VEN_1002&DEV_747E' }
        if ($hasMatchingGpu -or $ForceAfterburnerGpuProfile) {
            Copy-Item (Join-Path $kitRoot "profiles\afterburner\$gpuCfgName") (Join-Path $abProfilesDir $gpuCfgName) -Force
            Write-Ok "Restored RX 7800 XT OC/UV/fan profile ($gpuCfgName)"
        } else {
            Write-Skip "RX 7800 XT (VEN_1002&DEV_747E) not detected; skipped GPU-specific OC curve (pass -ForceAfterburnerGpuProfile to force)"
        }

        if (Test-Path $abExe) {
            $abAct = New-ScheduledTaskAction -Execute $abExe -Argument "/s"
            $abTrg = New-ScheduledTaskTrigger -AtLogOn
            $abPrn = New-ScheduledTaskPrincipal -UserId ([System.Security.Principal.WindowsIdentity]::GetCurrent().Name) -RunLevel Highest
            Register-ScheduledTask -TaskName "MSIAfterburner" -Action $abAct -Trigger $abTrg -Principal $abPrn -Force | Out-Null
            Write-Ok "Registered elevated MSIAfterburner logon task"
        }
    } else {
        Write-Warn "MSI Afterburner not installed at '$abProfilesDir'; re-run with -InstallApps or install Afterburner first"
    }
}

if ($IncludeRtssProfile) {
    Write-Section "Restoring RTSS Global Profile"
    $rtssProfilesDir = "${env:ProgramFiles(x86)}\RivaTuner Statistics Server\Profiles"
    $rtssExe = "${env:ProgramFiles(x86)}\RivaTuner Statistics Server\RTSS.exe"
    if (Test-Path $rtssProfilesDir) {
        $globalTarget = Join-Path $rtssProfilesDir "Global"
        $content = Get-Content (Join-Path $kitRoot "profiles\rtss\Global") -Raw
        $content = $content -replace '(?m)^Limit=\d+', "Limit=$FpsCap"
        Set-Content -Path $globalTarget -Value $content -Encoding ASCII -NoNewline
        Write-Ok "Restored RTSS Global profile (Limit=$FpsCap, SyncLimiter=1)"

        if (Test-Path $rtssExe) {
            $rtAct = New-ScheduledTaskAction -Execute $rtssExe
            $rtTrg = New-ScheduledTaskTrigger -AtLogOn
            $rtPrn = New-ScheduledTaskPrincipal -UserId ([System.Security.Principal.WindowsIdentity]::GetCurrent().Name) -RunLevel Highest
            Register-ScheduledTask -TaskName "RTSS" -Action $rtAct -Trigger $rtTrg -Principal $rtPrn -Force | Out-Null
            Write-Ok "Registered elevated RTSS logon task"
        }
    } else {
        Write-Warn "RTSS not installed at '$rtssProfilesDir'; re-run with -InstallApps or install RTSS first"
    }
}

if ($IncludeEqualizerAPO) {
    Write-Section "Restoring Equalizer APO Config"
    $eqConfigDir = "$env:ProgramFiles\EqualizerAPO\config"
    if (Test-Path $eqConfigDir) {
        Copy-Item (Join-Path $kitRoot "profiles\equalizer-apo\config.txt") (Join-Path $eqConfigDir "config.txt") -Force
        Copy-Item (Join-Path $kitRoot "profiles\equalizer-apo\PEQdB-SAMSUNG EO-IA500-15-filters.txt") (Join-Path $eqConfigDir "PEQdB-SAMSUNG EO-IA500-15-filters.txt") -Force
        Write-Ok "Restored config.txt and PEQdB-SAMSUNG EO-IA500-15-filters.txt"

        $childApos = Get-ChildItem "HKLM:\SOFTWARE\EqualizerAPO\Child APOs" -ErrorAction SilentlyContinue
        if (-not $childApos) {
            $configurator = "$env:ProgramFiles\EqualizerAPO\Configurator.exe"
            if (Test-Path $configurator) {
                Write-Warn "No audio device is bound to Equalizer APO yet; opening Configurator.exe so you can check your output device."
                Start-Process -FilePath $configurator
            }
        }
    } else {
        Write-Warn "Equalizer APO not installed at '$eqConfigDir'"
    }
}

if ($IncludePbo2Tuner) {
    Write-Section "Restoring PBO2 Curve Optimizer Startup Task"
    $cpuName = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name
    if ($cpuName -match 'AMD Ryzen') {
        & (Join-Path $kitRoot "profiles\pbo2-tuner\Install_Startup_Task.ps1") -Offset $PboOffset
    } else {
        Write-Skip "Non-Ryzen CPU ($cpuName); skipping PBO2 Tuner"
    }
}

if ($IncludeOpenRgbMemOff) {
    Write-Section "Restoring OpenRGB memoff Profile"
    $openRgbExe = @(
        "$env:ProgramFiles\OpenRGB\OpenRGB.exe",
        "${env:ProgramFiles(x86)}\OpenRGB\OpenRGB.exe"
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1

    if ($openRgbExe) {
        $openRgbAppData = Join-Path $env:APPDATA "OpenRGB"
        if (-not (Test-Path $openRgbAppData)) { New-Item -ItemType Directory -Force -Path $openRgbAppData | Out-Null }
        Copy-Item (Join-Path $kitRoot "profiles\openrgb\memoff.orp") (Join-Path $openRgbAppData "memoff.orp") -Force

        # Disable ROG Falchion HID detectors so OpenRGB --profile memoff never resets keyboard RGB
        $openRgbJson = Join-Path $openRgbAppData "OpenRGB.json"
        if (Test-Path $openRgbJson) {
            $pyCmd = Get-PythonCommand
            if ($pyCmd) {
                & $pyCmd -c "import json; p=r'$openRgbJson'; d=json.load(open(p,encoding='utf-8')); det=d.setdefault('Detectors',{}).setdefault('detectors',{}); det['ASUS ROG Falchion (Wired)']=False; det['ASUS ROG Falchion (Wireless)']=False; json.dump(d,open(p,'w',encoding='utf-8'),indent=4)"
                Write-Ok "Disabled ASUS ROG Falchion detectors in existing OpenRGB.json"
            } else {
                Write-Warn "Python not found to patch existing OpenRGB.json safely (disable ROG Falchion in OpenRGB Settings -> Supported Devices)"
            }
        } else {
            @{
                Detectors = @{
                    detectors = @{
                        "ASUS ROG Falchion (Wired)"    = $false
                        "ASUS ROG Falchion (Wireless)" = $false
                    }
                }
            } | ConvertTo-Json -Depth 4 | Set-Content -Path $openRgbJson -Encoding UTF8
            Write-Ok "Created OpenRGB.json with ASUS ROG Falchion detectors disabled"
        }

        $orgbAct = New-ScheduledTaskAction -Execute $openRgbExe -Argument "--profile memoff" -WorkingDirectory (Split-Path -Parent $openRgbExe)
        $orgbTrg = New-ScheduledTaskTrigger -AtLogOn
        $orgbPrn = New-ScheduledTaskPrincipal -UserId ([System.Security.Principal.WindowsIdentity]::GetCurrent().Name) -RunLevel Highest
        Register-ScheduledTask -TaskName "OpenRGB-MemOff" -Action $orgbAct -Trigger $orgbTrg -Principal $orgbPrn -Force | Out-Null
        Write-Ok "Restored memoff.orp and registered OpenRGB-MemOff logon task"
    } else {
        Write-Warn "OpenRGB.exe not found in Program Files; install OpenRGB (or pass -InstallApps) first"
    }
}

Write-Host "`n=====================================================" -ForegroundColor Green
Write-Host " Restore complete! Reboot Windows to apply all kernel/driver changes." -ForegroundColor Green
Write-Host "=====================================================" -ForegroundColor Green
