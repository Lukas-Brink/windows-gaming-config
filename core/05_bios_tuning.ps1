<#
.SYNOPSIS
    Exports, patches, and imports MSI A520M-A PRO + Ryzen 7 5700X3D BIOS settings via AMI SCEWIN.
.DESCRIPTION
    Can be run standalone via Apply-Bios.bat (e.g. after Clear CMOS / BIOS update) or as part of restore.ps1.
    Auto-clones DMTWEAKS/scewin into profiles\scewin\ if SCEWIN_64.exe is not present yet.
#>
[CmdletBinding()]
param(
    [string]$KitRoot = "",
    [switch]$SkipMemoryTweaks,
    [switch]$DisableSvm,
    [switch]$RetrainMemory,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
if (-not $KitRoot) {
    $KitRoot = Split-Path -Parent $PSScriptRoot
}
. (Join-Path $KitRoot "core\helpers.ps1")

# Self-elevate if launched standalone without Administrator privileges
if (-not (Test-IsAdmin)) {
    $forward = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"", "-KitRoot", "`"$KitRoot`"")
    if ($SkipMemoryTweaks) { $forward += "-SkipMemoryTweaks" }
    if ($DisableSvm)       { $forward += "-DisableSvm" }
    if ($RetrainMemory)    { $forward += "-RetrainMemory" }
    if ($Force)            { $forward += "-Force" }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $forward -Wait
    exit 0
}

Write-Section "BIOS NVRAM Optimization (AMI SCEWIN)"

# 1. Motherboard safety check
$board = (Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue).Product
if (-not $Force -and $board -notmatch 'A520M-A PRO') {
    Write-Skip "Motherboard '$board' is not MSI A520M-A PRO; skipping BIOS NVRAM tuning (use -Force to override)"
    return
}
Write-Ok "Verified motherboard: $board"

# 2. HVCI / Memory Integrity check (amifldrv64.sys cannot load while HVCI is ON)
$hvci = Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" -ErrorAction SilentlyContinue
if ($hvci -and $hvci.Enabled -eq 1) {
    Write-Warn "Windows Memory Integrity (HVCI) is ON; it blocks SCEWIN's amifldrv64.sys driver."
    Write-Warn "Turn OFF Core Isolation -> Memory Integrity, reboot, and re-run Apply-Bios.bat."
    return
}

# 3. Locate Python
$venvPy = Join-Path $KitRoot "tools\.venv\Scripts\python.exe"
$pyExe = if (Test-Path $venvPy) { $venvPy } else { Get-PythonCommand }
if (-not $pyExe) {
    Write-Warn "Python 3 not found. Install Python 3 (or run Restore.bat without -SkipApps) and re-run Apply-Bios.bat."
    return
}

# 4. Ensure SCEWIN binaries exist in profiles\scewin\ (auto-clone if missing)
$scewinDir = Join-Path $KitRoot "profiles\scewin"
if (-not (Test-Path $scewinDir)) { New-Item -ItemType Directory -Force -Path $scewinDir | Out-Null }

$requiredFiles = @("SCEWIN_64.exe", "amifldrv64.sys", "amigendrv64.sys")
$missingFiles = $requiredFiles | Where-Object { -not (Test-Path (Join-Path $scewinDir $_)) }

if ($missingFiles) {
    $gitCmd = Get-Command git -ErrorAction SilentlyContinue
    if (-not $gitCmd) {
        Write-Warn "SCEWIN binaries missing in '$scewinDir' and 'git' was not found to auto-clone them."
        Write-Warn "Install Git (or copy SCEWIN_64.exe, amifldrv64.sys, amigendrv64.sys from https://github.com/DMTWEAKS/scewin into profiles\scewin\) and re-run."
        return
    }
    Write-Host "  SCEWIN binaries not found locally; auto-cloning DMTWEAKS/scewin..." -ForegroundColor Gray
    $tmpClone = Join-Path $env:TEMP ("scewin-clone-" + [guid]::NewGuid().ToString("N"))
    try {
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            & $gitCmd.Source clone --quiet --depth 1 "https://github.com/DMTWEAKS/scewin.git" $tmpClone 2>$null
        } finally {
            $ErrorActionPreference = $prevEap
        }
        if ($LASTEXITCODE -ne 0) {
            Write-Warn "Failed to clone https://github.com/DMTWEAKS/scewin.git (check internet connection)"
            return
        }
        foreach ($f in $requiredFiles) {
            $src = Join-Path $tmpClone $f
            if (Test-Path $src) {
                Copy-Item -Path $src -Destination (Join-Path $scewinDir $f) -Force
            }
        }
        Write-Ok "Downloaded SCEWIN binaries into profiles\scewin\"
    } finally {
        if (Test-Path $tmpClone) { Remove-Item -Path $tmpClone -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

$missingAfter = $requiredFiles | Where-Object { -not (Test-Path (Join-Path $scewinDir $_)) }
if ($missingAfter) {
    Write-Warn "Still missing SCEWIN file(s): $($missingAfter -join ', ')"
    return
}

# 5. Export live NVRAM + save timestamped backup
$backupsDir = Join-Path $scewinDir "backups"
$logsDir    = Join-Path $scewinDir "logs"
New-Item -ItemType Directory -Force -Path $backupsDir, $logsDir | Out-Null

$stamp      = Get-Date -Format "yyyyMMdd-HHmmss"
$backupFile = Join-Path $backupsDir "nvram_backup_$stamp.txt"
$patchedFile = Join-Path $scewinDir "nvram_patched.txt"
$exportLog  = Join-Path $logsDir "export_$stamp.log"
$importLog  = Join-Path $logsDir "import_$stamp.log"
$scewinExe  = Join-Path $scewinDir "SCEWIN_64.exe"

Write-Host "  Exporting live BIOS NVRAM..." -ForegroundColor Gray
Push-Location $scewinDir
$prevEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
try {
    & $scewinExe /o /s $backupFile 2> $exportLog | Out-Null
    $exportExit = $LASTEXITCODE
} finally {
    $ErrorActionPreference = $prevEap
    Pop-Location
}

if ($exportExit -ne 0 -or -not (Test-Path $backupFile)) {
    Write-Warn "SCEWIN export failed (exit code $exportExit). See '$exportLog'."
    if (Test-Path $exportLog) { Get-Content $exportLog | ForEach-Object { Write-Host "    $_" -ForegroundColor DarkGray } }
    return
}
Write-Ok "Saved live NVRAM backup: backups\nvram_backup_$stamp.txt"

# 6. Patch NVRAM via tools\bios_tuner.py
$tunerPy = Join-Path $KitRoot "tools\bios_tuner.py"
$pyArgs = @($tunerPy, "--input", $backupFile, "--output", $patchedFile)
if ($SkipMemoryTweaks) { $pyArgs += "--skip-memory" }
if ($DisableSvm)       { $pyArgs += "--disable-svm" }
if ($RetrainMemory)    { $pyArgs += "--retrain-memory" }

$prevEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
try {
    $pyOutput = & $pyExe @pyArgs 2>&1
    $pyExit = $LASTEXITCODE
} finally {
    $ErrorActionPreference = $prevEap
}
foreach ($line in $pyOutput) {
    if ($line -match '^WARNING:|^WARN:') {
        Write-Warn "$line"
    } else {
        Write-Host "  $line" -ForegroundColor Gray
    }
}

if ($pyExit -eq 10) {
    Write-Skip "All target BIOS settings are already applied; no NVRAM write needed"
    return
}
if ($pyExit -ne 0 -or -not (Test-Path $patchedFile)) {
    Write-Warn "bios_tuner.py failed (exit code $pyExit); NVRAM was not modified"
    return
}

# 7. Import patched NVRAM via SCEWIN_64.exe
Write-Host "  Importing patched BIOS NVRAM..." -ForegroundColor Gray
Push-Location $scewinDir
$prevEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
try {
    & $scewinExe /i /s $patchedFile 2> $importLog | Out-Null
    $importExit = $LASTEXITCODE
} finally {
    $ErrorActionPreference = $prevEap
    Pop-Location
}

$logText = if (Test-Path $importLog) { Get-Content $importLog -Raw } else { "" }
if ($importExit -ne 0 -or $logText -notmatch 'Script file imported successfully') {
    Write-Warn "SCEWIN import reported an issue (exit code $importExit). Check '$importLog'."
    if ($logText) { Write-Host $logText -ForegroundColor DarkGray }
    return
}

Write-Ok "BIOS NVRAM updated cleanly (reboot required for changes to take effect)"
