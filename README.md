# Personal Windows 11 Gaming Full Restore Kit

> **Note:** This repository is built **specifically for my own desktop hardware and fresh-install workflow** (full restore out of the box), not as a generic public preset.

## Target Hardware & Stack
- **CPU:** AMD Ryzen 7 5700X3D (`-30` all-core Curve Optimizer via `PBO2 tuner`)
- **GPU:** AMD Radeon RX 7800 XT (MSI Afterburner OC/UV/fan curve + `amd-adlx` ADLXPybind low-latency 3D/display tuning + AMD UMD/KMD registry tweaks)
- **Display:** 144 Hz FreeSync (`24GL600F`, RTSS `138` FPS cap + `SyncLimiter=1`)
- **Audio:** Samsung EO-IA500 15-band PEQ (`Equalizer APO`)
- **RGB:** `ENE DRAM` `memoff.orp` via `OpenRGB` + `PawnIO` driver (`ASUS ROG Falchion` HID detectors disabled so keyboard RGB is untouched)

## Fresh Install Steps
1. Install Windows 11, **AMD Chipset Drivers**, and **AMD Adrenalin GPU Drivers**.
2. Clone this repo:
   ```powershell
   git clone https://github.com/Lukas-Brink/windows-gaming-config.git
   ```
3. *(For `-30` CPU Curve Optimizer)* Extract `PBO2 tuner.exe` and its DLL/SYS files into `profiles\pbo2-tuner\` (third-party binaries are excluded from Git via `.gitignore`).
4. Double-click **`Restore.bat`** (or run `restore.ps1`) and accept the UAC prompt.
5. Select your playback device in Equalizer APO `Configurator.exe` when prompted.
6. Reboot Windows.

## What `Restore.bat` / `restore.ps1` Does
1. **Installs Runtimes, Drivers & Tools (`core/01_apps_and_runtimes.ps1`):**
   - `VC++ 2015-2022` (x64 & x86), `DirectX End-User Runtime`, `7-Zip`, `Git`, `Python 3.14` + `amd-adlx` venv
   - `PawnIO` (`namazso.PawnIO`, required by OpenRGB for RAM SMBus control)
   - `MSI Afterburner`, `RTSS`, `OpenRGB`, `Equalizer APO`
2. **Windows, Power & Scheduler Tuning (`core/02_windows_tuning.ps1`):**
   - `AMD Ryzen High Performance` power plan, PCIe ASPM Off, USB Selective Suspend Off, 100% unparked cores
   - Hibernation & Fast Startup Off (`powercfg /h off`)
   - MMCSS Games priority (`SystemResponsiveness=10`, `Priority=6`, `Scheduling Category=High`, `SFIO Priority=High`)
   - `GlobalTimerResolutionRequests=1`, `PowerThrottlingOff=1`
   - MPO disabled (`OverlayTestMode=5`), optional `-EnableHAGS` (`HwSchMode=2`)
   - Game Mode ON, Game DVR / background capture OFF, responsive Visual Effects (ClearType & thumbnails kept)
   - Disables Background UWP Apps, Edge Startup Boost/Background Mode, `DiagTrack` telemetry, and OneDrive autostart
3. **Input & Network Latency (`core/03_input_and_network.ps1`):**
   - Mouse acceleration OFF (`0/0/0`), snappy keyboard repeat (`0`/`31`), StickyKeys/FilterKeys/ToggleKeys hotkeys disabled
   - `NetworkThrottlingIndex=0xffffffff`, Nagle's algorithm disabled (`TcpAckFrequency=1`, `TCPNoDelay=1`), RSC disabled, NIC power saving/EEE/Wake-on-LAN disabled, Delivery Optimization P2P disabled
4. **AMD Driver & ADLXPybind (`core/04_amd_and_adlx.ps1` + `tools/adlx_tuner.py`):**
   - Sets `PP_SclkDeepSleepDisable=1`, `TFQ="2"`, `SurfaceFormatReplacements="1"`, `ShaderCache="1"`, `AntiStuttering="1"`
   - Runs `adlx_tuner.py apply-low-latency` (Anti-Lag ON, SAM ON, V-Sync `WFVR_ALWAYS_OFF`, Tessellation `16X` Override, AFMF/Boost/Chill/FRTC/EnhancedSync/RIS/MLAA OFF, FreeSync ON, GPU Scaling OFF) without touching Afterburner clocks/fans
5. **Hardware & Audio Profiles (`profiles/`):**
   - Restores MSI Afterburner (`MSIAfterburner.cfg` + RX 7800 XT profile) & logon task
   - Restores RTSS `Global` (`Limit=138`, `SyncLimiter=1`) & logon task
   - Restores Equalizer APO `config.txt` + `PEQdB-SAMSUNG EO-IA500-15-filters.txt`
   - Installs `PBO2_Tuner_CO` (`-30` at startup/logon/wake) into `C:\ProgramData\PBO2-Tuner`
   - Restores OpenRGB `memoff.orp`, disables `ASUS ROG Falchion` detectors in `OpenRGB.json`, and registers `OpenRGB-MemOff` logon task

## Optional Flags (`restore.ps1`)
- `-SkipApps` — Skip `winget` / Equalizer APO / venv installation
- `-EnableHAGS` — Enable Hardware-Accelerated GPU Scheduling (`HwSchMode = 2`)
- `-AllowAppVsync` — Use `WFVR_OFF_UNLESS_APP_SPECIFIES` instead of `WFVR_ALWAYS_OFF`
- `-DnsProvider Cloudflare|Quad9|Google` — Set IPv4 DNS on active NICs (default `None`)
- `-FpsCap <int>` — Override RTSS FPS cap (default `138`)
- `-PboOffset <int>` — Override PBO2 Curve Optimizer offset (default `-30`)
