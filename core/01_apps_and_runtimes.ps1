# Installs all required runtimes, drivers (PawnIO), and gaming/audio utilities.

param(
    [string]$KitRoot = ""
)

if (-not $KitRoot) {
    $KitRoot = Split-Path -Parent $PSScriptRoot
}

Write-Section "Apps, Runtimes, PawnIO & ADLX Environment"

function Install-WingetPkg {
    param([string]$Id, [string]$DisplayName)
    $winget = Get-Command winget -ErrorAction SilentlyContinue
    if (-not $winget) {
        Write-Warn "winget not found; skipping $DisplayName ($Id)"
        return
    }
    $installed = winget list --id $Id --exact 2>&1 | Out-String
    if ($installed -match [regex]::Escape($Id)) {
        Write-Skip "$DisplayName already installed"
        return
    }
    Write-Host "  Installing $DisplayName ($Id)..." -ForegroundColor Gray
    winget install --id $Id --exact --accept-package-agreements --accept-source-agreements --silent | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Write-Ok "Installed $DisplayName"
    } else {
        Write-Warn "winget returned exit code $LASTEXITCODE for $DisplayName (may require reboot or manual install)"
    }
}

# Core runtimes & utilities
Install-WingetPkg -Id "Microsoft.VCRedist.2015+.x64" -DisplayName "Visual C++ 2015-2022 x64"
Install-WingetPkg -Id "Microsoft.VCRedist.2015+.x86" -DisplayName "Visual C++ 2015-2022 x86"
Install-WingetPkg -Id "Microsoft.DirectX"           -DisplayName "DirectX End-User Runtime"
Install-WingetPkg -Id "7zip.7zip"                   -DisplayName "7-Zip"
Install-WingetPkg -Id "Git.Git"                     -DisplayName "Git"

if (-not (Get-PythonCommand)) {
    Install-WingetPkg -Id "Python.Python.3.14" -DisplayName "Python 3.14"
} else {
    Write-Skip "Python 3 already installed"
}

# Hardware/RGB/Tuning stack (PawnIO is required by OpenRGB for ENE DRAM SMBus access)
Install-WingetPkg -Id "namazso.PawnIO"     -DisplayName "PawnIO Driver"
Install-WingetPkg -Id "Guru3D.Afterburner" -DisplayName "MSI Afterburner"
Install-WingetPkg -Id "Guru3D.RTSS"        -DisplayName "RivaTuner Statistics Server"
Install-WingetPkg -Id "OpenRGB.OpenRGB"    -DisplayName "OpenRGB"

# Equalizer APO (official SourceForge installer)
$eqDir = "$env:ProgramFiles\EqualizerAPO"
if (Test-Path $eqDir) {
    Write-Skip "Equalizer APO already installed"
} else {
    $eqInstaller = Join-Path $env:TEMP "EqualizerAPO-Setup.exe"
    $eqUrl = "https://sourceforge.net/projects/equalizerapo/files/latest/download"
    Write-Host "  Downloading Equalizer APO installer..." -ForegroundColor Gray
    try {
        & curl.exe -L -A "Mozilla/5.0" -o $eqInstaller $eqUrl
        if ((Test-Path $eqInstaller) -and ((Get-Item $eqInstaller).Length -gt 1MB)) {
            Write-Host "  Launching Equalizer APO setup (follow prompts and select your audio device)..." -ForegroundColor Yellow
            Start-Process -FilePath $eqInstaller -Wait
        } else {
            Write-Warn "Equalizer APO download was incomplete; install manually from https://sourceforge.net/projects/equalizerapo/"
        }
    } catch {
        Write-Warn "Could not download Equalizer APO automatically: $($_.Exception.Message)"
    }
}

# Local Python venv with amd-adlx for ADLXPybind GPU tuning
$amdGpu = Get-PrimaryAmdGpu
if ($amdGpu) {
    $pyExe = Get-PythonCommand
    $venvDir = Join-Path $KitRoot "tools\.venv"
    $venvPy = Join-Path $venvDir "Scripts\python.exe"
    if (-not (Test-Path $venvPy)) {
        if ($pyExe) {
            Write-Host "  Creating ADLX Python venv and installing amd-adlx..." -ForegroundColor Gray
            & $pyExe -m venv $venvDir
            & $venvPy -m pip install --upgrade pip amd-adlx | Out-Null
            if ($LASTEXITCODE -eq 0) {
                Write-Ok "Installed amd-adlx in tools\.venv"
            } else {
                Write-Warn "Failed to install amd-adlx; verify internet and Python version (3.10-3.14)"
            }
        } else {
            Write-Warn "Python not found in PATH yet; open a new shell and run tools\adlx_tuner.py after installing Python"
        }
    } else {
        Write-Skip "ADLX Python venv already ready"
    }
}
