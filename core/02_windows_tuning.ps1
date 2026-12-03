# Core Windows CPU, power, scheduling, timer, graphics, and debloat optimizations.

param(
    [switch]$EnableHAGS
)

Write-Section "Windows Power, CPU, Scheduler & Debloat Tuning"

# 1. Power Plan: Windows Balanced + Windows 11 "Best Performance" power mode (optimal for Zen 3 / 5700X3D)
$schemes = powercfg /list | Out-String
$winBalanced = "381b4222-f694-41f0-9685-ff5bb260df2e"

if ($schemes -match [regex]::Escape($winBalanced)) {
    powercfg /setactive $winBalanced | Out-Null
    Write-Ok "Power plan set to Windows Balanced"
} else {
    powercfg /duplicatescheme $winBalanced | Out-Null
    powercfg /setactive $winBalanced | Out-Null
    Write-Ok "Power plan created & set to Windows Balanced"
}

# Set Windows 11 Power Mode overlay to "Best Performance" (DED574B5-45A0-4F42-8737-46345C09C238)
$bestPerfOverlay = [Guid]"ded574b5-45a0-4f42-8737-46345c09c238"
$overlaySet = $false
try {
    if (-not ("WinPowerOverlay" -as [type])) {
        Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class WinPowerOverlay {
    [DllImport("powrprof.dll", EntryPoint = "PowerSetActiveOverlayScheme")]
    public static extern uint PowerSetActiveOverlayScheme(Guid OverlaySchemeGuid);
}
"@
    }
    if ([WinPowerOverlay]::PowerSetActiveOverlayScheme($bestPerfOverlay) -eq 0) {
        $overlaySet = $true
    }
} catch {
    $overlaySet = $false
}

if ($overlaySet) {
    Write-Ok "Windows Power Mode set to Best Performance"
} else {
    Set-RegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes" -Name "ActiveOverlayAcPowerScheme" -Value $bestPerfOverlay.ToString() -Type String
    Write-Warn "Could not apply Best Performance overlay via powrprof.dll; wrote registry fallback. Verify Settings > System > Power > Power mode = Best Performance."
}

# Disable PCIe ASPM (0 = Off), disable USB selective suspend (0 = Off), unpark all cores (100%), EPP = 0
powercfg /setacvalueindex SCHEME_CURRENT SUB_PCIEXPRESS ee12f906-d277-404b-b6da-e5fa1a576df5 0 | Out-Null
powercfg /setacvalueindex SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0 | Out-Null
powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR 0cc5b647-c1df-4637-891a-dec35c318583 100 | Out-Null
powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR 36687f9e-e3a5-4dbf-b1dc-15eb381c6863 0 | Out-Null
powercfg /setactive SCHEME_CURRENT | Out-Null
Write-Ok "Disabled PCIe ASPM, USB selective suspend, and CPU core parking on AC"

# 2. Disable Hibernation & Fast Startup (clean boots + reclaims SSD space)
powercfg /h off | Out-Null
Set-RegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power" -Name "HiberbootEnabled" -Value 0 -Type DWord
Set-RegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Power" -Name "HibernateEnabled" -Value 0 -Type DWord
Write-Ok "Disabled Hibernation and Fast Startup"

# 3. MMCSS Gaming Scheduling Priority
$sysProf = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile"
Set-RegValue -Path $sysProf -Name "SystemResponsiveness" -Value 10 -Type DWord
$gamesTask = "$sysProf\Tasks\Games"
Set-RegValue -Path $gamesTask -Name "GPU Priority" -Value 8 -Type DWord
Set-RegValue -Path $gamesTask -Name "Priority" -Value 6 -Type DWord
Set-RegValue -Path $gamesTask -Name "Scheduling Category" -Value "High" -Type String
Set-RegValue -Path $gamesTask -Name "SFIO Priority" -Value "High" -Type String
Write-Ok "Configured MMCSS Games priority (SystemResponsiveness=10, Priority=6, High/High)"

# 4. Global Timer Resolution Requests & Power Throttling Off
Set-RegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel" -Name "GlobalTimerResolutionRequests" -Value 1 -Type DWord
Set-RegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling" -Name "PowerThrottlingOff" -Value 1 -Type DWord
Write-Ok "Enabled GlobalTimerResolutionRequests=1 and PowerThrottlingOff=1"

# 5. Disable MPO (Multi-Plane Overlay) + Optional HAGS
Set-RegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows\Dwm" -Name "OverlayTestMode" -Value 5 -Type DWord
Write-Ok "Disabled MPO (OverlayTestMode=5)"

if ($EnableHAGS) {
    Set-RegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" -Name "HwSchMode" -Value 2 -Type DWord
    Write-Ok "Enabled Hardware-Accelerated GPU Scheduling (HwSchMode=2)"
}

# 6. Game Mode ON, Game DVR / Background Capture OFF
Set-RegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "AllowAutoGameMode" -Value 1 -Type DWord
Set-RegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "AutoGameModeEnabled" -Value 1 -Type DWord
Set-RegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "ShowStartupPanel" -Value 0 -Type DWord
Set-RegValue -Path "HKCU:\Software\Microsoft\GameBar" -Name "UseNexusForGameBarEnabled" -Value 0 -Type DWord
Set-RegValue -Path "HKCU:\System\GameConfigStore" -Name "GameDVR_Enabled" -Value 0 -Type DWord
Set-RegValue -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR" -Name "AppCaptureEnabled" -Value 0 -Type DWord
Set-RegValue -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR" -Name "AllowGameDVR" -Value 0 -Type DWord
Write-Ok "Enabled Game Mode and disabled Game DVR / background capture"

# 7. Visual Effects (snappy animations off, crisp fonts & thumbnails kept)
Set-RegValue -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects" -Name "VisualFXSetting" -Value 3 -Type DWord
Set-RegValue -Path "HKCU:\Control Panel\Desktop" -Name "MenuShowDelay" -Value "20" -Type String
Set-RegValue -Path "HKCU:\Control Panel\Desktop" -Name "DragFullWindows" -Value "1" -Type String
Set-RegValue -Path "HKCU:\Control Panel\Desktop" -Name "FontSmoothing" -Value "2" -Type String
Set-RegValue -Path "HKCU:\Control Panel\Desktop\WindowMetrics" -Name "MinAnimate" -Value "0" -Type String
Set-RegValue -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name "TaskbarAnimations" -Value 0 -Type DWord
Set-RegValue -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name "IconsOnly" -Value 0 -Type DWord
Set-RegValue -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" -Name "EnableTransparency" -Value 0 -Type DWord
Write-Ok "Configured responsive Visual Effects (animations/transparency off, ClearType & thumbnails kept)"

# 8. Background Overhead & Debloat (functionality only)
Set-RegValue -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications" -Name "GlobalUserDisabled" -Value 1 -Type DWord
Set-RegValue -Path "HKLM:\SOFTWARE\Policies\Microsoft\Edge" -Name "StartupBoostEnabled" -Value 0 -Type DWord
Set-RegValue -Path "HKLM:\SOFTWARE\Policies\Microsoft\Edge" -Name "BackgroundModeEnabled" -Value 0 -Type DWord
Set-RegValue -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection" -Name "AllowTelemetry" -Value 0 -Type DWord

# Remove OneDrive / Edge autostart from HKCU Run if present (safe, non-destructive)
foreach ($runName in @('OneDrive', 'OneDriveSetup')) {
    Remove-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run" -Name $runName -ErrorAction SilentlyContinue
}
Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run" -ErrorAction SilentlyContinue | ForEach-Object {
    $_.PSObject.Properties | Where-Object { $_.Name -like 'MicrosoftEdgeAutoLaunch*' } | ForEach-Object {
        Remove-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run" -Name $_.Name -ErrorAction SilentlyContinue
    }
}

# Disable DiagTrack (Connected User Experiences and Telemetry)
$diag = Get-Service -Name "DiagTrack" -ErrorAction SilentlyContinue
if ($diag) {
    if ($diag.Status -eq 'Running') { Stop-Service -Name "DiagTrack" -Force -ErrorAction SilentlyContinue }
    Set-Service -Name "DiagTrack" -StartupType Disabled -ErrorAction SilentlyContinue
    Write-Ok "Disabled DiagTrack telemetry service"
}
Write-Ok "Reduced background UWP/Edge/OneDrive overhead"
