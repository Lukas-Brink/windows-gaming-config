<#
.SYNOPSIS
    Personal Windows 11 Full Gaming & Low-Latency Restore Script.
.DESCRIPTION
    Full-restore script tailored for my desktop hardware:
      - CPU: AMD Ryzen 7 5700X3D (-30 CO + 100 W / 65 A / 95 A limits via PBO2 Tuner)
      - GPU: AMD Radeon RX 7800 XT (MSI Afterburner + ADLXPybind + AMD UMD/KMD)
      - Display: 144 Hz FreeSync (RTSS 138 FPS cap + SyncLimiter=1)
      - Audio: Samsung EO-IA500 PEQ (Equalizer APO)
      - RGB: ENE DRAM memoff via OpenRGB + PawnIO (ROG Falchion detector disabled)
#>
[CmdletBinding()]
param(
    [switch]$SkipApps,
    [switch]$SkipPrereqCheck,
    [switch]$SkipWindowsTuning,
    [switch]$SkipInputNetwork,
    [switch]$SkipAmdAdlx,
    [switch]$SkipBios,

    [switch]$EnableHAGS,
    [switch]$AllowAppVsync,
    [switch]$DisableSvm,
    [ValidateSet('None', 'Cloudflare', 'Quad9', 'Google')]
    [string]$DnsProvider = 'None',
    [int]$FpsCap = 138,
    [int]$PboOffset = -30,
    [int]$PboPpt = 100,
    [int]$PboTdc = 65,
    [int]$PboEdc = 95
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

Write-Host "=====================================================" -ForegroundColor Cyan
Write-Host " Personal Windows 11 Gaming Full Restore" -ForegroundColor Cyan
Write-Host "=====================================================" -ForegroundColor Cyan

# Step 0: Prerequisites check & guided setup
if (-not $SkipPrereqCheck) {
    & (Join-Path $kitRoot "core\00_prerequisites.ps1") -KitRoot $kitRoot -SkipAmdAdlx:$SkipAmdAdlx -SkipBios:$SkipBios
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
}

# Step 1: Apps, runtimes, PawnIO & ADLX venv
if (-not $SkipApps) {
    & (Join-Path $kitRoot "core\01_apps_and_runtimes.ps1") -KitRoot $kitRoot
}

# Step 2: Windows CPU, power, MMCSS, timer & debloat tuning
if (-not $SkipWindowsTuning) {
    & (Join-Path $kitRoot "core\02_windows_tuning.ps1") -EnableHAGS:$EnableHAGS
}

# Step 3: Input & Network latency tuning
if (-not $SkipInputNetwork) {
    & (Join-Path $kitRoot "core\03_input_and_network.ps1") -DnsProvider $DnsProvider
}

# Step 4: AMD Driver + ADLXPybind
if (-not $SkipAmdAdlx) {
    & (Join-Path $kitRoot "core\04_amd_and_adlx.ps1") -AllowAppVsync:$AllowAppVsync -KitRoot $kitRoot
}

# Step 5: BIOS NVRAM Optimization (SCEWIN + bios_tuner.py)
if (-not $SkipBios) {
    & (Join-Path $kitRoot "core\05_bios_tuning.ps1") -KitRoot $kitRoot -DisableSvm:$DisableSvm
}

# Step 5: MSI Afterburner
Write-Section "Restoring MSI Afterburner Profile"
$abProfilesDir = "${env:ProgramFiles(x86)}\MSI Afterburner\Profiles"
$abExe = "${env:ProgramFiles(x86)}\MSI Afterburner\MSIAfterburner.exe"
$gpuCfgName = "VEN_1002&DEV_747E&SUBSYS_53261849&REV_C8&BUS_38&DEV_0&FN_0.cfg"
if (Test-Path $abProfilesDir) {
    Copy-Item (Join-Path $kitRoot "profiles\afterburner\MSIAfterburner.cfg") (Join-Path $abProfilesDir "MSIAfterburner.cfg") -Force
    Copy-Item (Join-Path $kitRoot "profiles\afterburner\$gpuCfgName") (Join-Path $abProfilesDir $gpuCfgName) -Force
    Write-Ok "Restored MSIAfterburner.cfg and RX 7800 XT OC/UV/fan profile"

    if (Test-Path $abExe) {
        $abAct = New-ScheduledTaskAction -Execute $abExe -Argument "/s"
        $abTrg = New-ScheduledTaskTrigger -AtLogOn
        $abPrn = New-ScheduledTaskPrincipal -UserId ([System.Security.Principal.WindowsIdentity]::GetCurrent().Name) -RunLevel Highest
        Register-ScheduledTask -TaskName "MSIAfterburner" -Action $abAct -Trigger $abTrg -Principal $abPrn -Force | Out-Null
        Write-Ok "Registered elevated MSIAfterburner logon task"
    }
} else {
    Write-Warn "MSI Afterburner not installed at '$abProfilesDir'"
}

# Step 6: RTSS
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
    Write-Warn "RTSS not installed at '$rtssProfilesDir'"
}

# Step 7: Equalizer APO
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
            Write-Warn "No audio device is bound to Equalizer APO yet; opening Configurator.exe so you can select your output device."
            Start-Process -FilePath $configurator
        }
    }
} else {
    Write-Warn "Equalizer APO not installed at '$eqConfigDir'"
}

# Step 8: PBO2 Tuner (-30 CO + 100 W / 65 A / 95 A limits)
Write-Section "Restoring PBO2 Curve Optimizer Startup Task"
& (Join-Path $kitRoot "profiles\pbo2-tuner\Install_Startup_Task.ps1") -Offset $PboOffset -PPT $PboPpt -TDC $PboTdc -EDC $PboEdc

# Step 9: OpenRGB (ENE DRAM memoff + ROG Falchion detector disabled)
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
            Write-Warn "Python not found to patch existing OpenRGB.json safely"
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
    Write-Warn "OpenRGB.exe not found in Program Files"
}

Write-Host "`n=====================================================" -ForegroundColor Green
Write-Host " Full restore complete! Reboot Windows to apply all changes." -ForegroundColor Green
Write-Host "=====================================================" -ForegroundColor Green
Read-Host "Press Enter to exit"
