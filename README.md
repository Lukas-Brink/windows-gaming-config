# Windows 11 Gaming & Low-Latency Restore Kit

A portable, zero-personal-data setup script for turning a fresh Windows 11 installation into a tuned, low-latency gaming system out of the box.

## Quick Start

### Option 1: Shareable Core Setup (Anyone / Any Gaming PC)
Double-click **`Restore-Core-Only.bat`** (or run `restore.ps1 -InstallApps`).
- Installs core runtimes (`VC++ 2015-2022 x86/x64`, `DirectX`, `Python 3.14`, `7-Zip`, `Git`)
- Applies Windows power, MMCSS, timer resolution, Game Mode/DVR, MPO, hibernation/Fast Startup, Visual Effects, and debloat tweaks
- Applies mouse/keyboard raw input fixes & network latency tuning (Nagle off, RSC off, `NetworkThrottlingIndex` off, NIC power saving off, Delivery Optimization P2P off)
- Auto-detects AMD GPUs and runs **ADLXPybind** (`amd-adlx`) low-latency 3D/display tuning + AMD UMD/KMD latency keys (skips cleanly on non-AMD GPUs; never touches MSI Afterburner clocks/fans)

### Option 2: Full Hardware + Audio Profile Restore
Double-click **`Restore-My-Full-Setup.bat`** (or run `restore.ps1 -MyFullSetup`).
Runs everything in Core, plus:
- Installs **MSI Afterburner**, **RTSS**, **OpenRGB**, and **Equalizer APO**
- Restores **MSI Afterburner** global config + RX 7800 XT OC/UV/fan profile (only applied if `VEN_1002&DEV_747E` is detected, or `-ForceAfterburnerGpuProfile`) + elevated logon task
- Restores **RTSS** global profile (`Limit=138`, `SyncLimiter=1`, OSD) + elevated logon task
- Restores **Equalizer APO** `config.txt` + `PEQdB-SAMSUNG EO-IA500-15-filters.txt`
- Restores **PBO2 Tuner** (`-30` Curve Optimizer at boot/logon/wake for AMD Ryzen CPUs) in `C:\ProgramData\PBO2-Tuner` *(note: third-party PBO2 Tuner binaries are excluded from this repository via `.gitignore`; extract `PBO2 tuner.exe` + its DLL/SYS files into `profiles\pbo2-tuner\` before running with `-IncludePbo2Tuner` or `-MyFullSetup`)*
- Restores **OpenRGB** `memoff.orp`, disables `ASUS ROG Falchion (Wired)/(Wireless)` detectors in `OpenRGB.json` so keyboard RGB isn't reset, and registers the logon task

## Useful Flags (`restore.ps1`)
| Flag | Description |
|---|---|
| `-InstallApps` | Install core runtimes/tools via `winget` (and `amd-adlx` venv on AMD GPUs) |
| `-EnableHAGS` | Enable Hardware-Accelerated GPU Scheduling (`HwSchMode = 2`) |
| `-AllowAppVsync` | Use `WFVR_OFF_UNLESS_APP_SPECIFIES` in ADLX instead of `WFVR_ALWAYS_OFF` |
| `-DnsProvider Cloudflare\|Quad9\|Google` | Set IPv4 DNS on active NICs (default `None` leaves DHCP DNS untouched) |
| `-FpsCap <int>` | Override RTSS global FPS cap when using `-IncludeRtssProfile` (default `138`) |
| `-PboOffset <int>` | Override PBO2 Curve Optimizer offset when using `-IncludePbo2Tuner` (default `-30`) |
| `-IncludeAfterburnerProfile` | Restore Afterburner settings & GPU profile |
| `-IncludeRtssProfile` | Restore RTSS `Global` profile & startup task |
| `-IncludeEqualizerAPO` | Restore Equalizer APO `config.txt` & `PEQdB-SAMSUNG EO-IA500-15-filters.txt` |
| `-IncludePbo2Tuner` | Install PBO2 Tuner `-30` CO startup/wake task (Ryzen only) |
| `-IncludeOpenRgbMemOff` | Restore OpenRGB `memoff.orp` & startup task |
| `-MyFullSetup` | Enables `-InstallApps` + all profile flags above |

## Fresh Install Order
1. Install Windows 11, **AMD Chipset Drivers**, and **AMD Adrenalin GPU Drivers**.
2. Copy the `win11-gaming-restore` folder to the new PC.
3. Run **`Restore-My-Full-Setup.bat`** (or **`Restore-Core-Only.bat`** if sharing with a friend) and accept the UAC prompt.
4. If using Equalizer APO on a fresh Windows install, select your playback device in `Configurator.exe` when prompted (or run `C:\Program Files\EqualizerAPO\Configurator.exe`).
5. Reboot Windows.
