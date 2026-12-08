# Personal Windows 11 Gaming Full Restore Kit

> **Note:** This repository is built **specifically for my own desktop hardware and fresh-install workflow** (full restore out of the box), not as a generic public preset.

## Target Hardware & Stack
- **Motherboard & BIOS:** MSI A520M-A PRO (`MS-7C96`, BIOS `1.L9`) — automated NVRAM tuning via AMI `SCEWIN_64.exe` + `tools/bios_tuner.py`
- **CPU:** AMD Ryzen 7 5700X3D (`-30` all-core Curve Optimizer + `100 W / 65 A / 95 A` limits via `PBO2 tuner`)
- **RAM:** 32 GB (`2×16 GB`) Klevv `KD4AGU880-36A180Z` (`A-XMP Profile 1` capped at **`DDR4-3200` / `1600 MHz` FCLK** `1:1:1`, `Gear Down Enabled`, `VDDP 0.900 V` / `VDDG 0.950 V` — `3600 MT/s` dual-rank threw OCCT `CPU+RAM` errors on A520M-A PRO)
- **GPU:** AMD Radeon RX 7800 XT (MSI Afterburner OC/UV/fan curve + `amd-adlx` ADLXPybind low-latency 3D/display tuning + AMD UMD/KMD registry tweaks)
- **Display:** 144 Hz FreeSync (`24GL600F`, RTSS `138` FPS cap + `SyncLimiter=1`)
- **Audio:** Samsung EO-IA500 15-band PEQ (`Equalizer APO`)
- **RGB:** `ENE DRAM` `memoff.orp` via `OpenRGB` + `PawnIO` driver (`ASUS ROG Falchion` HID detectors disabled so keyboard RGB is untouched)

> **Third-Party Binary Disclaimer (`profiles/pbo2-tuner/`):** This repo bundles the minimal runtime binaries for PBO2 Tuner CLI (`PBO2 tuner.exe`, `PBO2 tuner.exe.config`, `ZenStates-Core.dll`, `inpoutx64.dll`, `Newtonsoft.Json.dll`) as-is for fresh-install convenience, since the upstream project is no longer actively updated. They are third-party binaries and are not maintained by this repository.

---

## Fresh Install Steps (Full Restore)
1. Install Windows 11 and clone (or download) this repo:
   ```powershell
   git clone https://github.com/Lukas-Brink/windows-gaming-config.git
   ```
2. Double-click **`Restore.bat`** (or run `restore.ps1`) and accept the UAC prompt.
   - **First run (`core/00_prerequisites.ps1`):** Checks all prerequisites (`winget`, `Git`, `Python 3`, `SCEWIN` binaries, `Memory Integrity (HVCI) = OFF`, `BIOS A-XMP Profile 1`, **AMD Chipset Drivers**, **AMD Adrenalin GPU Drivers**, and **`PBO2 tuner.exe`**).
   - If anything is missing, it offers to auto-install/configure what it can (Git, Python 3.14, `DMTWEAKS/scewin`, and disabling HVCI in the registry) and then prompts you with the remaining manual steps (e.g., installing AMD Chipset/Adrenalin drivers, enabling **`A-XMP` → `Profile 1`** in BIOS, or rebooting for HVCI).
   - Once all prerequisites are met, re-run **`Restore.bat`** and it proceeds straight through the full restore.
3. Select your playback device in Equalizer APO `Configurator.exe` when prompted.
4. **Reboot Windows.**

---

## Standalone BIOS Re-Apply (`Apply-Bios.bat`) — After Clear CMOS or BIOS Update

Use **`Apply-Bios.bat`** (or `core/05_bios_tuning.ps1`) whenever CMOS is cleared or you update the BIOS and want to re-apply only the BIOS optimizations without re-running the full Windows restore.

### Prerequisites (for Standalone `Apply-Bios.bat`)
1. **Administrator privileges** (`Apply-Bios.bat` / `05_bios_tuning.ps1` self-prompts via UAC).
2. **Python 3.10+** available in `PATH` or `tools\.venv\` (used by `tools/bios_tuner.py`).
3. **Git** available in `PATH` *(used to auto-clone `SCEWIN_64.exe`, `amifldrv64.sys`, and `amigendrv64.sys` from [`DMTWEAKS/scewin`](https://github.com/DMTWEAKS/scewin) into `profiles\scewin\` on first run — or place those three files there manually for offline use)*.
4. **Memory Integrity (HVCI) = OFF** in **Windows Security → Device Security → Core Isolation details** (otherwise Windows blocks `amifldrv64.sys`).
5. **MSI A520M-A PRO** motherboard (the script verifies `Win32_BaseBoard.Product` so it won't touch another PC by accident).

### Step-by-Step (Recommended Order After CMOS Clear)
1. **Enable XMP in Click BIOS first (recommended):**
   - Reboot → tap **`Del`** → set **`A-XMP` → `Profile 1`** (optionally set **DRAM Frequency** = **`DDR4-3200`** & **FCLK Frequency** = **`1600MHz`**, or let `Apply-Bios.bat` set them) → **`F10`** (Save & Exit).
   - *Why:* Enabling XMP inside MSI Click BIOS runs MSI's live SPD reader cleanly. Injecting XMP from `2667` → `3200/3600` purely via `SCEWIN` bypasses SPD training and can trigger HII prompt mismatches or a failed POST.
2. **Run `Apply-Bios.bat`:**
   - Double-click **`Apply-Bios.bat`** and accept the UAC prompt.
   - It automatically:
     1. Clones `DMTWEAKS/scewin` into `profiles\scewin\` if `SCEWIN_64.exe` is missing.
     2. Exports your live NVRAM to `profiles\scewin\backups\nvram_backup_<timestamp>.txt`.
     3. Patches target settings via `tools\bios_tuner.py` and validates every block.
     4. Imports `profiles\scewin\nvram_patched.txt` via `SCEWIN_64.exe` (skipping the import if everything is already applied).
3. **Reboot Windows.**
   - If memory voltages/timings changed (`Memory Fast Boot` is automatically set to `Disabled` for one cycle), the first POST will take **~5–15 seconds longer** while DDR4 retrains cleanly.
   - *(Optional)* Once back in Windows, run `Apply-Bios.bat` a second time (or skip if happy) — when no memory timings/voltages need changing, it flips `Memory Fast Boot` back to `Enabled` for faster cold boots.

### Alternative / Edge-Case Scenarios
- **What if XMP is NOT detected (`2667 MT/s` / JEDEC) when you run `Apply-Bios.bat`?**
  - `bios_tuner.py` prints a `WARNING: A-XMP (or manual DDR4-3200+ OC) is NOT active...` message, **safely skips** the `DDR4-3200` frequency/voltage/timing edits (`Memory Clock Speed`, `DRAM Frequency`, `FCLK`, `UCLK`, `VDDP`, `VDDG`, `Gear Down Mode`) so it cannot cause a no-POST, and **still applies** all safe CPU/fabric/latency settings (`DF Cstates`, `Global C-state`, `CPPC`, `TSME/SMEE`, `Spread Spectrum`).
  - Whenever you're ready for `DDR4-3200`: reboot → press `Del` → enable **`A-XMP` → `Profile 1`** → `F10` → boot Windows → run **`Apply-Bios.bat`** again to cap `DDR4-3200` / `1600 MHz` FCLK (`UCLK==MEMCLK`), `VDDP 900 mV`, and `VDDG 950 mV`.
- **If you want CPU/latency tweaks only (leave RAM untouched):**
  ```powershell
  .\core\05_bios_tuning.ps1 -SkipMemoryTweaks
  ```
- **If Memory Integrity (HVCI) is ON:**
  - `05_bios_tuning.ps1` detects HVCI, prints a warning, and skips cleanly without failing the rest of `Restore.bat`. Turn **Memory Integrity** Off in Windows Security, reboot, and run `Apply-Bios.bat`.
- **If Python or Git is missing during standalone `Apply-Bios.bat`:**
  - Install them with `winget install Python.Python.3.14` / `winget install Git.Git` (or run `Restore.bat` without `-SkipApps`), or drop `SCEWIN_64.exe`, `amifldrv64.sys`, and `amigendrv64.sys` manually into `profiles\scewin\`.
- **If a memory change fails to POST (`No-POST` recovery on A520M-A PRO):**
  - The A520M-A PRO has no rear Clear CMOS button. Power off completely, unplug the PSU cable, press the case power button once to drain capacitors, and short the two **`JBAT1`** pins (bottom-right of the motherboard) with a screwdriver for 5–10 seconds.
- **If you don't need WSL2 / Docker / VMs and want VBS off:**
  - By default `SVM Mode` (`Enabled`) and `IOMMU` (`Auto`) are preserved for programming/virtualization. Pass **`-DisableSvm`** (`.\core\05_bios_tuning.ps1 -DisableSvm` or `.\restore.ps1 -DisableSvm`) to disable `SVM Mode`.

---

## What `Restore.bat` / `restore.ps1` Does
0. **Prerequisites Check & Guided Setup (`core/00_prerequisites.ps1`):**
   - Verifies `winget`, `Git`, `Python 3`, `SCEWIN` binaries, `Memory Integrity (HVCI) = OFF`, `BIOS A-XMP Profile 1` (`>= 3200 MT/s`), AMD Chipset Drivers, AMD Adrenalin GPU Drivers, and `PBO2 tuner.exe`
   - Auto-installs/configures what it can (`Git`, `Python 3.14`, `DMTWEAKS/scewin`, HVCI registry toggle) and prompts for any remaining manual prerequisites before applying changes
1. **Installs Runtimes, Drivers & Tools (`core/01_apps_and_runtimes.ps1`):**
   - `VC++ 2015-2022` (x64 & x86), `DirectX End-User Runtime`, `7-Zip`, `Git`, `Python 3.14` + `amd-adlx` venv
   - `PawnIO` (`namazso.PawnIO`, required by OpenRGB for RAM SMBus control)
   - `MSI Afterburner`, `RTSS`, `OpenRGB`, `Equalizer APO`
2. **Windows, Power & Scheduler Tuning (`core/02_windows_tuning.ps1`):**
   - `Windows Balanced` power plan + `Best Performance` power mode, PCIe ASPM Off, USB Selective Suspend Off, 100% unparked cores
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
5. **BIOS NVRAM Optimization (`core/05_bios_tuning.ps1` + `tools/bios_tuner.py`):**
   - Auto-clones `DMTWEAKS/scewin` if missing, backs up live NVRAM, and applies:
     - **DDR4-3200 Stability & Latency** *(when `A-XMP` or `>=3200` OC is active)*: Caps speed to **`DDR4-3200`** (`Memory Clock Speed = 1600MHz`, `DRAM Frequency = DDR4-3200`), **`FCLK Frequency = 1600MHz`**, **`UCLK == MEMCLK`**, `VDDP = 900 mV` (`0.900 V`), `VDDG = 950 mV` (`0.950 V`, headroom below `1.10 V` `VSOC`), `Gear Down Mode = Enabled`, `Power Down Enable = Auto`, and automatic `Memory Fast Boot = Disabled` for one clean retrain whenever memory settings change
     - **CPU, Fabric & Bus Latency:** `DF Cstates = Disabled`, `Global C-state Control = Enabled`, `CPPC = Enabled`, `CPPC Preferred Cores = Disabled` (for smoother 1% lows on single-CCD X3D), `TSME = Disabled`, `SMEE = Disable`, `SB Clock Spread Spectrum = Disabled`, `Re-Size BAR = Enabled`, `Above 4G = Enabled`, `ASPM Support = Disabled`
     - **Virtualization:** Preserves `SVM Mode = Enabled` and `IOMMU = Auto` for WSL2/Docker/VMs (unless `-DisableSvm` is passed)
6. **Hardware & Audio Profiles (`profiles/`):**
   - Restores MSI Afterburner (`MSIAfterburner.cfg` + RX 7800 XT profile) & logon task
   - Restores RTSS `Global` (`Limit=138`, `SyncLimiter=1`) & logon task
   - Restores Equalizer APO `config.txt` + `PEQdB-SAMSUNG EO-IA500-15-filters.txt`
   - Installs `PBO2_Tuner_CO` (`-30` CO + `100 W / 65 A / 95 A` limits at startup/logon/wake) into `C:\ProgramData\PBO2-Tuner`
   - Restores OpenRGB `memoff.orp`, disables `ASUS ROG Falchion` detectors in `OpenRGB.json`, and registers `OpenRGB-MemOff` logon task

---

## Optional Flags

### `restore.ps1`
- `-SkipPrereqCheck` — Skip the initial prerequisites check and guided setup (`00_prerequisites.ps1`)
- `-SkipApps` — Skip `winget` / Equalizer APO / venv installation
- `-SkipWindowsTuning` — Skip Windows/MMCSS/power/debloat tweaks
- `-SkipInputNetwork` — Skip mouse/keyboard/NIC latency tweaks
- `-SkipAmdAdlx` — Skip AMD UMD/KMD & ADLXPybind tuning
- `-SkipBios` — Skip BIOS NVRAM tuning (`05_bios_tuning.ps1`)
- `-DisableSvm` — Disable `SVM Mode` (virtualization/VBS) during BIOS tuning
- `-EnableHAGS` — Enable Hardware-Accelerated GPU Scheduling (`HwSchMode = 2`)
- `-AllowAppVsync` — Use `WFVR_OFF_UNLESS_APP_SPECIFIES` instead of `WFVR_ALWAYS_OFF`
- `-DnsProvider Cloudflare|Quad9|Google` — Set IPv4 DNS on active NICs (default `None`)
- `-FpsCap <int>` — Override RTSS FPS cap (default `138`)
- `-PboOffset <int>` — Override PBO2 Curve Optimizer offset (default `-30`)
- `-PboPpt <int>` — Override PBO2 PPT limit in watts (default `100`, `0` to leave at stock/BIOS)
- `-PboTdc <int>` — Override PBO2 TDC limit in amps (default `65`, `0` to leave at stock/BIOS)
- `-PboEdc <int>` — Override PBO2 EDC limit in amps (default `95`, `0` to leave at stock/BIOS)

### `Apply-Bios.bat` / `core/05_bios_tuning.ps1`
- `-SkipMemoryTweaks` — Apply only CPU/fabric/bus tweaks and leave RAM voltages/timings untouched
- `-RetrainMemory` — Force `Memory Fast Boot = Disabled` so the next reboot runs full DDR4 training
- `-DisableSvm` — Disable `SVM Mode` (virtualization)
- `-Force` — Bypass the `A520M-A PRO` motherboard check
