# AMD Driver UMD/KMD latency tweaks and ADLXPybind (amd-adlx) 3D/Display tuning.
# Never modifies GPU clocks, voltage, power limits, or fan curves (safe with MSI Afterburner).

param(
    [switch]$AllowAppVsync,
    [string]$KitRoot = ""
)

if (-not $KitRoot) {
    $KitRoot = Split-Path -Parent $PSScriptRoot
}

Write-Section "AMD Driver Registry & ADLXPybind Tuning"

$amdGpu = Get-PrimaryAmdGpu
if (-not $amdGpu) {
    Write-Skip "No AMD Radeon GPU detected; skipping AMD/ADLX tuning"
    return
}
Write-Ok "Detected GPU: $($amdGpu.Name)"

# 1. AMD Display Driver KMD/UMD latency & performance registry values
$classKey = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}"
$gpuSubKeys = Get-ChildItem $classKey -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' }
$appliedReg = $false

foreach ($sub in $gpuSubKeys) {
    $props = Get-ItemProperty $sub.PSPath -ErrorAction SilentlyContinue
    if ($props.DriverDesc -match 'AMD|Radeon') {
        Set-RegValue -Path $sub.PSPath -Name "PP_SclkDeepSleepDisable" -Value 1 -Type DWord
        $umdPath = Join-Path $sub.PSPath "UMD"
        if (Test-Path $umdPath) {
            Set-RegValue -Path $umdPath -Name "TFQ"                       -Value "2" -Type String
            Set-RegValue -Path $umdPath -Name "SurfaceFormatReplacements" -Value "1" -Type String
            Set-RegValue -Path $umdPath -Name "ShaderCache"               -Value "1" -Type String
            Set-RegValue -Path $umdPath -Name "AntiStuttering"            -Value "1" -Type String
        }
        $appliedReg = $true
        Write-Ok "Applied AMD KMD/UMD latency keys on $($sub.PSChildName) ($($props.DriverDesc))"
    }
}
if (-not $appliedReg) {
    Write-Warn "AMD display driver class registry key not found yet (install AMD Adrenalin drivers first)"
}

# 2. Run ADLXPybind low-latency 3D/Display tuner
$venvPy = Join-Path $KitRoot "tools\.venv\Scripts\python.exe"
$tunerPy = Join-Path $KitRoot "tools\adlx_tuner.py"
$pyToUse = if (Test-Path $venvPy) { $venvPy } else { Get-PythonCommand }

if ($pyToUse -and (Test-Path $tunerPy)) {
    # Ensure amd-adlx is present if using system Python
    if ($pyToUse -ne $venvPy) {
        & $pyToUse -c "import adlx" 2>$null
        if ($LASTEXITCODE -ne 0) {
            Write-Host "  Installing amd-adlx..." -ForegroundColor Gray
            & $pyToUse -m pip install amd-adlx | Out-Null
        }
    }
    $adlxArgs = @($tunerPy, "apply-low-latency")
    if ($AllowAppVsync) { $adlxArgs += "--allow-app-vsync" }
    & $pyToUse @adlxArgs
    if ($LASTEXITCODE -eq 0) {
        Write-Ok "Applied ADLXPybind low-latency 3D & Display profile"
    } else {
        Write-Warn "adlx_tuner.py returned exit code $LASTEXITCODE (ensure AMD Adrenalin driver is installed)"
    }
} else {
    Write-Warn "Python or adlx_tuner.py unavailable; run ADLX tuning after Python + AMD driver install"
}
