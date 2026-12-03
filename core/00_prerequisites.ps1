<#
.SYNOPSIS
    Checks all prerequisites for restore.ps1 and helps install/configure what it can.
.DESCRIPTION
    Exits with code 0 when all prerequisites are met.
    Exits with code 2 when prerequisites are still missing/pending user action.
#>
[CmdletBinding()]
param(
    [string]$KitRoot = "",
    [switch]$SkipAmdAdlx,
    [switch]$SkipBios
)

$ErrorActionPreference = 'Stop'
if (-not $KitRoot) {
    $KitRoot = Split-Path -Parent $PSScriptRoot
}
. (Join-Path $KitRoot "core\helpers.ps1")

function Refresh-SessionPath {
    $machine = [Environment]::GetEnvironmentVariable("Path", "Machine")
    $user    = [Environment]::GetEnvironmentVariable("Path", "User")
    $env:Path = @($machine, $user) -join ";"
}

function Test-AmdChipsetInstalled {
    $schemes = powercfg /list 2>$null | Out-String
    if ($schemes -match '9935e61f-1661-40c5-ae2f-8495027d5d5d') {
        return $true
    }
    $uninstallPaths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )
    $chipsetPkg = Get-ItemProperty $uninstallPaths -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -match 'AMD[_\s]+Chipset' } |
        Select-Object -First 1
    return [bool]$chipsetPkg
}

function Test-AmdAdrenalinInstalled {
    $classKey = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}"
    $gpuSubKeys = Get-ChildItem $classKey -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' }
    foreach ($sub in $gpuSubKeys) {
        $props = Get-ItemProperty $sub.PSPath -ErrorAction SilentlyContinue
        if ($props.DriverDesc -match 'AMD|Radeon' -and (Test-Path (Join-Path $sub.PSPath "UMD"))) {
            return $true
        }
    }
    return $false
}

function Get-PrereqStatus {
    $items = [System.Collections.Generic.List[psobject]]::new()

    $board = (Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue).Product
    $isTargetBoard = ($board -match 'A520M-A PRO')

    # 1. winget
    $hasWinget = [bool](Get-Command winget -ErrorAction SilentlyContinue)
    $items.Add([pscustomobject]@{
        Id       = 'winget'
        Name     = 'winget (App Installer)'
        Met      = $hasWinget
        AutoFix  = $false
        Detail   = if ($hasWinget) { 'Available' } else { 'Install "App Installer" from Microsoft Store' }
    })

    # 2. Git
    $hasGit = [bool](Get-Command git -ErrorAction SilentlyContinue)
    $items.Add([pscustomobject]@{
        Id       = 'git'
        Name     = 'Git'
        Met      = $hasGit
        AutoFix  = $hasWinget
        Detail   = if ($hasGit) { 'Installed' } else { 'Required to auto-clone SCEWIN & run tools (winget: Git.Git)' }
    })

    # 3. Python 3
    $pyCmd = Get-PythonCommand
    $hasPython = [bool]$pyCmd
    $items.Add([pscustomobject]@{
        Id       = 'python'
        Name     = 'Python 3'
        Met      = $hasPython
        AutoFix  = $hasWinget
        Detail   = if ($hasPython) { "Installed ($pyCmd)" } else { 'Required for ADLX & BIOS NVRAM tools (winget: Python.Python.3.14)' }
    })

    # 4. SCEWIN binaries (when BIOS tuning is applicable)
    if (-not $SkipBios -and $isTargetBoard) {
        $scewinDir = Join-Path $KitRoot "profiles\scewin"
        $reqFiles = @("SCEWIN_64.exe", "amifldrv64.sys", "amigendrv64.sys")
        $missingScewin = $reqFiles | Where-Object { -not (Test-Path (Join-Path $scewinDir $_)) }
        $hasScewin = (-not $missingScewin)
        $items.Add([pscustomobject]@{
            Id       = 'scewin'
            Name     = 'AMI SCEWIN binaries'
            Met      = $hasScewin
            AutoFix  = $true
            Detail   = if ($hasScewin) { 'Present in profiles\scewin\' } else { 'Auto-clones from DMTWEAKS/scewin once Git is installed' }
        })

        # 5. Memory Integrity (HVCI)
        $hvci = Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" -ErrorAction SilentlyContinue
        $hvciOff = (-not $hvci -or $hvci.Enabled -ne 1)
        $items.Add([pscustomobject]@{
            Id       = 'hvci'
            Name     = 'Memory Integrity (HVCI) OFF'
            Met      = $hvciOff
            AutoFix  = $true
            Detail   = if ($hvciOff) { 'Disabled' } else { 'Currently ON (blocks amifldrv64.sys; requires reboot after disabling)' }
        })

        # 6. BIOS A-XMP Profile 1 (>= 3200 MT/s)
        $maxMemSpeed = (Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue | Measure-Object -Property ConfiguredClockSpeed -Maximum).Maximum
        $xmpActive = ($maxMemSpeed -ge 3200)
        $items.Add([pscustomobject]@{
            Id       = 'xmp'
            Name     = 'BIOS A-XMP Profile 1 (>= 3200 MT/s)'
            Met      = $xmpActive
            AutoFix  = $false
            Detail   = if ($xmpActive) { "Active ($maxMemSpeed MT/s)" } else { "Currently $maxMemSpeed MT/s; reboot -> Del -> enable A-XMP Profile 1 -> F10" }
        })
    }

    # 7. AMD Chipset Drivers
    $hasChipset = Test-AmdChipsetInstalled
    $items.Add([pscustomobject]@{
        Id       = 'chipset'
        Name     = 'AMD Chipset Drivers'
        Met      = $hasChipset
        AutoFix  = $false
        Detail   = if ($hasChipset) { 'Detected' } else { 'Download & install from https://www.amd.com/en/support' }
    })

    # 8. AMD Adrenalin GPU Drivers (if AMD GPU present & not skipped)
    $amdGpu = Get-PrimaryAmdGpu
    if ($amdGpu -and -not $SkipAmdAdlx) {
        $hasAdrenalin = Test-AmdAdrenalinInstalled
        $items.Add([pscustomobject]@{
            Id       = 'adrenalin'
            Name     = 'AMD Adrenalin GPU Drivers'
            Met      = $hasAdrenalin
            AutoFix  = $false
            Detail   = if ($hasAdrenalin) { "Detected ($($amdGpu.Name))" } else { 'Download & install from https://www.amd.com/en/support' }
        })
    }

    # 9. PBO2 Tuner binaries
    $pboLocal   = Join-Path $KitRoot "profiles\pbo2-tuner\PBO2 tuner.exe"
    $pboProgram = Join-Path $env:ProgramData "PBO2-Tuner\PBO2 tuner.exe"
    $hasPbo2 = (Test-Path $pboLocal) -or (Test-Path $pboProgram)
    $items.Add([pscustomobject]@{
        Id       = 'pbo2'
        Name     = 'PBO2 Tuner binaries'
        Met      = $hasPbo2
        AutoFix  = $false
        Detail   = if ($hasPbo2) { 'Present' } else { "Extract 'PBO2 tuner.exe' & its DLL/SYS files into '$KitRoot\profiles\pbo2-tuner\'" }
    })

    return $items
}

function Show-PrereqReport {
    param([Parameter(Mandatory)]$Items)
    Write-Section "Prerequisites Check"
    foreach ($item in $Items) {
        if ($item.Met) {
            Write-Ok "$($item.Name) - $($item.Detail)"
        } elseif ($item.AutoFix) {
            Write-Warn "[AUTO-SETUP] $($item.Name) - $($item.Detail)"
        } else {
            Write-Host "  [MISSING] $($item.Name) - $($item.Detail)" -ForegroundColor Red
        }
    }
}

$status = Get-PrereqStatus
Show-PrereqReport -Items $status

$missing = @($status | Where-Object { -not $_.Met })
if ($missing.Count -eq 0) {
    Write-Ok "All prerequisites are met! Proceeding with restore..."
    exit 0
}

Write-Host ""
Write-Warn "$($missing.Count) prerequisite(s) are not met yet."

$autoFixable = @($missing | Where-Object { $_.AutoFix })
$needsReboot = $false

if ($autoFixable.Count -gt 0) {
    Write-Host "`nThe script can automatically set up:" -ForegroundColor Cyan
    foreach ($item in $autoFixable) {
        Write-Host "  - $($item.Name)" -ForegroundColor White
    }
    $reply = Read-Host "`nInstall / configure these automatically now? [Y/n]"
    if ([string]::IsNullOrWhiteSpace($reply) -or $reply -match '^[Yy]') {
        foreach ($item in $autoFixable) {
            switch ($item.Id) {
                'git' {
                    Write-Host "  Installing Git via winget..." -ForegroundColor Gray
                    winget install --id Git.Git --exact --accept-package-agreements --accept-source-agreements --silent | Out-Null
                    Refresh-SessionPath
                    if (Get-Command git -ErrorAction SilentlyContinue) {
                        Write-Ok "Installed Git"
                    } else {
                        Write-Warn "Git installation did not complete; install manually or check internet"
                    }
                }
                'python' {
                    Write-Host "  Installing Python 3.14 via winget..." -ForegroundColor Gray
                    winget install --id Python.Python.3.14 --exact --accept-package-agreements --accept-source-agreements --silent | Out-Null
                    Refresh-SessionPath
                    if (Get-PythonCommand) {
                        Write-Ok "Installed Python 3"
                    } else {
                        Write-Warn "Python 3 installation did not complete; install manually or check internet"
                    }
                }
                'scewin' {
                    $gitCmd = Get-Command git -ErrorAction SilentlyContinue
                    if (-not $gitCmd) {
                        Write-Warn "Cannot clone SCEWIN yet because Git is not available"
                    } else {
                        $scewinDir = Join-Path $KitRoot "profiles\scewin"
                        if (-not (Test-Path $scewinDir)) { New-Item -ItemType Directory -Force -Path $scewinDir | Out-Null }
                        $tmpClone = Join-Path $env:TEMP ("scewin-clone-" + [guid]::NewGuid().ToString("N"))
                        Write-Host "  Cloning DMTWEAKS/scewin into profiles\scewin\..." -ForegroundColor Gray
                        try {
                            $prevEap = $ErrorActionPreference
                            $ErrorActionPreference = 'Continue'
                            try {
                                & $gitCmd.Source clone --quiet --depth 1 "https://github.com/DMTWEAKS/scewin.git" $tmpClone 2>$null
                            } finally {
                                $ErrorActionPreference = $prevEap
                            }
                            if ($LASTEXITCODE -eq 0) {
                                foreach ($f in @("SCEWIN_64.exe", "amifldrv64.sys", "amigendrv64.sys")) {
                                    $src = Join-Path $tmpClone $f
                                    if (Test-Path $src) {
                                        Copy-Item -Path $src -Destination (Join-Path $scewinDir $f) -Force
                                    }
                                }
                                Write-Ok "Downloaded SCEWIN binaries into profiles\scewin\"
                            } else {
                                Write-Warn "Failed to clone DMTWEAKS/scewin (check internet connection)"
                            }
                        } finally {
                            if (Test-Path $tmpClone) { Remove-Item -Path $tmpClone -Recurse -Force -ErrorAction SilentlyContinue }
                        }
                    }
                }
                'hvci' {
                    Set-RegValue -Path "HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" -Name "Enabled" -Value 0 -Type DWord
                    $needsReboot = $true
                    Write-Ok "Disabled Memory Integrity (HVCI) in registry (reboot required to take effect)"
                }
            }
        }
    }
}

# Re-check all prerequisites after auto-setup
$statusAfter = Get-PrereqStatus
$stillMissing = @($statusAfter | Where-Object { -not $_.Met })

if ($stillMissing.Count -eq 0 -and -not $needsReboot) {
    Write-Host ""
    Write-Ok "All prerequisites are now met! Continuing with restore..."
    exit 0
}

Write-Section "Manual Prerequisites Needed"
$stepNum = 1
if ($needsReboot) {
    Write-Host "  $stepNum. Reboot Windows so Memory Integrity (HVCI) = OFF takes effect." -ForegroundColor Yellow
    $stepNum++
}
foreach ($item in $stillMissing) {
    if ($item.Id -eq 'hvci' -and $needsReboot) { continue }
    Write-Host "  $stepNum. $($item.Name): $($item.Detail)" -ForegroundColor Yellow
    $stepNum++
}

$needAmdDrivers = $stillMissing | Where-Object { $_.Id -in @('chipset', 'adrenalin') }
if ($needAmdDrivers) {
    $openAmd = Read-Host "`nOpen AMD Drivers & Support (https://www.amd.com/en/support) in your browser? [y/N]"
    if ($openAmd -match '^[Yy]') {
        Start-Process "https://www.amd.com/en/support"
    }
}

Write-Host "`nOnce these prerequisites are complete, re-run Restore.bat (or restore.ps1)." -ForegroundColor Cyan
Read-Host "Press Enter to exit"
exit 2
