"""ADLXPybind (amd-adlx) low-latency & performance GPU tuner.

Explicitly avoids GPU clock, voltage, power-limit, and fan setters so
MSI Afterburner overclocks and fan curves are never modified or overridden.
"""

from __future__ import annotations

import argparse
import gc
import json
from pathlib import Path
from typing import Any

from adlx import ADLX

BACKUP_PATH = Path(__file__).with_name("baseline_backup.json")


def _safe_call(fn, default=None) -> Any:
    try:
        return fn()
    except Exception as exc:
        return f"<error: {exc}>"


def _enum_name(val: Any) -> Any:
    return getattr(val, "name", val)


def _check_result(label: str, res: ADLX.ADLX_RESULT) -> str:
    ok_codes = {
        ADLX.ADLX_RESULT.ADLX_OK,
        getattr(ADLX.ADLX_RESULT, "ADLX_ALREADY_ENABLED", ADLX.ADLX_RESULT.ADLX_OK),
        getattr(ADLX.ADLX_RESULT, "ADLX_ALREADY_DISABLED", ADLX.ADLX_RESULT.ADLX_OK),
    }
    status = "OK" if res in ok_codes else f"WARN({res.name})"
    return f"{label}: {status}"


def _snapshot_inside(system: ADLX.IADLXSystem) -> dict[str, Any]:
    report: dict[str, Any] = {"gpus": [], "displays": [], "global_3d": {}}
    gpus = system.GetGPUs()
    s3d = system.Get3DSettingsServices()
    ds = system.GetDisplaysServices()
    ts = system.GetGPUTuningServices()

    afmf = _safe_call(s3d.GetAMDFluidMotionFrames)
    if afmf and not isinstance(afmf, str):
        report["global_3d"]["AFMF"] = {
            "supported": _safe_call(afmf.IsSupported),
            "enabled": _safe_call(afmf.IsEnabled),
        }

    rsr = _safe_call(s3d.GetRadeonSuperResolution)
    if rsr and not isinstance(rsr, str):
        report["global_3d"]["RadeonSuperResolution"] = {
            "supported": _safe_call(rsr.IsSupported),
            "enabled": _safe_call(rsr.IsEnabled),
        }

    for gpu in gpus:
        if gpu.Type() == ADLX.ADLX_GPU_TYPE.GPUTYPE_UNDEFINED:
            continue

        sam = _safe_call(lambda: ts.GetSmartAccessMemory(gpu))
        anti_lag = s3d.GetAntiLag(gpu)
        boost = s3d.GetBoost(gpu)
        chill = s3d.GetChill(gpu)
        esync = s3d.GetEnhancedSync(gpu)
        vsync = s3d.GetWaitForVerticalRefresh(gpu)
        frtc = s3d.GetFrameRateTargetControl(gpu)
        ris = s3d.GetImageSharpening(gpu)
        af = s3d.GetAnisotropicFiltering(gpu)
        aa = s3d.GetAntiAliasing(gpu)
        mlaa = s3d.GetMorphologicalAntiAliasing(gpu)
        tess = s3d.GetTessellation(gpu)
        fsr = s3d.GetFidelityFXSuperResolution(gpu)

        report["gpus"].append(
            {
                "name": _safe_call(gpu.Name),
                "vram_mb": _safe_call(gpu.TotalVRAM),
                "afterburner_or_custom_tuning_active": (
                    not _safe_call(lambda: ts.IsAtFactory(gpu))
                ),
                "smart_access_memory": {
                    "supported": _safe_call(sam.IsSupported) if sam else False,
                    "enabled": _safe_call(sam.IsEnabled) if sam else None,
                },
                "3d_settings": {
                    "AntiLag": {
                        "supported": _safe_call(anti_lag.IsSupported),
                        "enabled": _safe_call(anti_lag.IsEnabled),
                    },
                    "RadeonBoost": {
                        "supported": _safe_call(boost.IsSupported),
                        "enabled": _safe_call(boost.IsEnabled),
                    },
                    "RadeonChill": {
                        "supported": _safe_call(chill.IsSupported),
                        "enabled": _safe_call(chill.IsEnabled),
                    },
                    "EnhancedSync": {
                        "supported": _safe_call(esync.IsSupported),
                        "enabled": _safe_call(esync.IsEnabled),
                    },
                    "WaitForVerticalRefresh": {
                        "supported": _safe_call(vsync.IsSupported),
                        "enabled": _safe_call(vsync.IsEnabled),
                        "mode": _enum_name(_safe_call(vsync.GetMode)),
                    },
                    "FrameRateTargetControl": {
                        "supported": _safe_call(frtc.IsSupported),
                        "enabled": _safe_call(frtc.IsEnabled),
                    },
                    "ImageSharpening": {
                        "supported": _safe_call(ris.IsSupported),
                        "enabled": _safe_call(ris.IsEnabled),
                    },
                    "AnisotropicFiltering": {
                        "supported": _safe_call(af.IsSupported),
                        "enabled": _safe_call(af.IsEnabled),
                        "level": _enum_name(_safe_call(af.GetLevel)),
                    },
                    "AntiAliasing": {
                        "supported": _safe_call(aa.IsSupported),
                        "mode": _enum_name(_safe_call(aa.GetMode)),
                        "method": _enum_name(_safe_call(aa.GetMethod)),
                    },
                    "MorphologicalAA": {
                        "supported": _safe_call(mlaa.IsSupported),
                        "enabled": _safe_call(mlaa.IsEnabled),
                    },
                    "Tessellation": {
                        "supported": _safe_call(tess.IsSupported),
                        "mode": _enum_name(_safe_call(tess.GetMode)),
                        "level": _enum_name(_safe_call(tess.GetLevel)),
                    },
                    "FidelityFXSuperResolution": {
                        "supported": _safe_call(fsr.IsSupported),
                        "enabled": _safe_call(fsr.IsEnabled),
                    },
                },
            }
        )

    for disp in ds.GetDisplays():
        fs = ds.GetFreeSync(disp)
        gs = ds.GetGPUScaling(disp)
        vsr = ds.GetVirtualSuperResolution(disp)
        report["displays"].append(
            {
                "name": _safe_call(disp.Name),
                "connector": _enum_name(_safe_call(disp.ConnectorType)),
                "native_resolution": _safe_call(disp.NativeResolution),
                "refresh_rate_hz": _safe_call(disp.RefreshRate),
                "freesync": {
                    "supported": _safe_call(fs.IsSupported),
                    "enabled": _safe_call(fs.IsEnabled),
                },
                "gpu_scaling": {
                    "supported": _safe_call(gs.IsSupported),
                    "enabled": _safe_call(gs.IsEnabled),
                },
                "vsr": {
                    "supported": _safe_call(vsr.IsSupported),
                    "enabled": _safe_call(vsr.IsEnabled),
                },
            }
        )
    return report


def _apply_low_latency_inside(
    system: ADLX.IADLXSystem, allow_app_vsync: bool = False
) -> list[str]:
    logs: list[str] = []
    s3d = system.Get3DSettingsServices()
    ds = system.GetDisplaysServices()
    ts = system.GetGPUTuningServices()

    afmf = _safe_call(s3d.GetAMDFluidMotionFrames)
    if afmf and not isinstance(afmf, str) and afmf.IsSupported():
        if afmf.IsEnabled():
            logs.append(_check_result("AFMF -> False", afmf.SetEnabled(False)))
        else:
            logs.append("AFMF: already False")

    rsr = _safe_call(s3d.GetRadeonSuperResolution)
    if rsr and not isinstance(rsr, str) and rsr.IsSupported():
        if rsr.IsEnabled():
            logs.append(_check_result("RSR -> False", rsr.SetEnabled(False)))
        else:
            logs.append("RSR: already False")

    for gpu in system.GetGPUs():
        if gpu.Type() == ADLX.ADLX_GPU_TYPE.GPUTYPE_UNDEFINED:
            continue
        gname = gpu.Name()

        # Smart Access Memory (ReBAR) - safe to ensure enabled; does not touch clocks/fans
        sam = _safe_call(lambda: ts.GetSmartAccessMemory(gpu))
        if sam and not isinstance(sam, str) and sam.IsSupported():
            if not sam.IsEnabled():
                logs.append(_check_result(f"[{gname}] SAM -> True", sam.SetEnabled(True)))
            else:
                logs.append(f"[{gname}] SAM: already True")

        # Anti-Lag ON
        anti_lag = s3d.GetAntiLag(gpu)
        if anti_lag.IsSupported():
            if not anti_lag.IsEnabled():
                logs.append(_check_result(f"[{gname}] AntiLag -> True", anti_lag.SetEnabled(True)))
            else:
                logs.append(f"[{gname}] AntiLag: already True")

        # Disable latency/jitter/overhead toggles
        for label, iface in [
            ("RadeonBoost", s3d.GetBoost(gpu)),
            ("RadeonChill", s3d.GetChill(gpu)),
            ("EnhancedSync", s3d.GetEnhancedSync(gpu)),
            ("FRTC", s3d.GetFrameRateTargetControl(gpu)),
            ("ImageSharpening", s3d.GetImageSharpening(gpu)),
            ("AnisotropicFiltering", s3d.GetAnisotropicFiltering(gpu)),
            ("MorphologicalAA", s3d.GetMorphologicalAntiAliasing(gpu)),
        ]:
            if iface.IsSupported():
                if iface.IsEnabled():
                    logs.append(_check_result(f"[{gname}] {label} -> False", iface.SetEnabled(False)))
                else:
                    logs.append(f"[{gname}] {label}: already False")

        # Anti-Aliasing -> Use Application Settings
        aa = s3d.GetAntiAliasing(gpu)
        if aa.IsSupported():
            if aa.GetMode() != ADLX.ADLX_ANTI_ALIASING_MODE.AA_MODE_USE_APP_SETTINGS:
                logs.append(
                    _check_result(
                        f"[{gname}] AntiAliasing -> USE_APP_SETTINGS",
                        aa.SetMode(ADLX.ADLX_ANTI_ALIASING_MODE.AA_MODE_USE_APP_SETTINGS),
                    )
                )
            else:
                logs.append(f"[{gname}] AntiAliasing: already USE_APP_SETTINGS")

        # Wait for Vertical Refresh (VSync)
        vsync = s3d.GetWaitForVerticalRefresh(gpu)
        if vsync.IsSupported():
            target_vsync = (
                ADLX.ADLX_WAIT_FOR_VERTICAL_REFRESH_MODE.WFVR_OFF_UNLESS_APP_SPECIFIES
                if allow_app_vsync
                else ADLX.ADLX_WAIT_FOR_VERTICAL_REFRESH_MODE.WFVR_ALWAYS_OFF
            )
            if vsync.GetMode() != target_vsync:
                logs.append(
                    _check_result(
                        f"[{gname}] WaitForVerticalRefresh -> {target_vsync.name}",
                        vsync.SetMode(target_vsync),
                    )
                )
            else:
                logs.append(f"[{gname}] WaitForVerticalRefresh: already {target_vsync.name}")

        # Tessellation -> Override 16x (caps heavy 32x/64x geometry overhead)
        tess = s3d.GetTessellation(gpu)
        if tess.IsSupported():
            if tess.GetMode() != ADLX.ADLX_TESSELLATION_MODE.T_MODE_OVERRIDE_APP_SETTINGS:
                logs.append(
                    _check_result(
                        f"[{gname}] Tessellation Mode -> OVERRIDE",
                        tess.SetMode(ADLX.ADLX_TESSELLATION_MODE.T_MODE_OVERRIDE_APP_SETTINGS),
                    )
                )
            if tess.GetLevel() != ADLX.ADLX_TESSELLATION_LEVEL.T_LEVEL_16X:
                logs.append(
                    _check_result(
                        f"[{gname}] Tessellation Level -> 16X",
                        tess.SetLevel(ADLX.ADLX_TESSELLATION_LEVEL.T_LEVEL_16X),
                    )
                )

    for disp in ds.GetDisplays():
        dname = disp.Name()
        fs = ds.GetFreeSync(disp)
        if fs.IsSupported():
            if not fs.IsEnabled():
                logs.append(_check_result(f"[{dname}] FreeSync -> True", fs.SetEnabled(True)))
            else:
                logs.append(f"[{dname}] FreeSync: already True")

        gs = ds.GetGPUScaling(disp)
        if gs.IsSupported():
            if gs.IsEnabled():
                logs.append(_check_result(f"[{dname}] GPUScaling -> False", gs.SetEnabled(False)))
            else:
                logs.append(f"[{dname}] GPUScaling: already False")

        vsr = ds.GetVirtualSuperResolution(disp)
        if vsr.IsSupported():
            if vsr.IsEnabled():
                logs.append(_check_result(f"[{dname}] VSR -> False", vsr.SetEnabled(False)))
            else:
                logs.append(f"[{dname}] VSR: already False")

    return logs


def _restore_inside(system: ADLX.IADLXSystem, backup: dict[str, Any]) -> list[str]:
    logs: list[str] = []
    s3d = system.Get3DSettingsServices()
    ds = system.GetDisplaysServices()

    for gpu, g_snap in zip(system.GetGPUs(), backup.get("gpus", [])):
        if gpu.Type() == ADLX.ADLX_GPU_TYPE.GPUTYPE_UNDEFINED:
            continue
        s = g_snap.get("3d_settings", {})
        if "WaitForVerticalRefresh" in s:
            mode_name = s["WaitForVerticalRefresh"]["mode"]
            mode_enum = getattr(ADLX.ADLX_WAIT_FOR_VERTICAL_REFRESH_MODE, mode_name, None)
            if mode_enum is not None:
                logs.append(
                    _check_result(
                        f"[{gpu.Name()}] Restore WaitForVerticalRefresh -> {mode_name}",
                        s3d.GetWaitForVerticalRefresh(gpu).SetMode(mode_enum),
                    )
                )
        if "Tessellation" in s:
            mode_name = s["Tessellation"]["mode"]
            lvl_name = s["Tessellation"]["level"]
            mode_enum = getattr(ADLX.ADLX_TESSELLATION_MODE, mode_name, None)
            lvl_enum = getattr(ADLX.ADLX_TESSELLATION_LEVEL, lvl_name, None)
            tess = s3d.GetTessellation(gpu)
            if mode_enum is not None:
                logs.append(_check_result(f"[{gpu.Name()}] Restore Tessellation Mode -> {mode_name}", tess.SetMode(mode_enum)))
            if lvl_enum is not None:
                logs.append(_check_result(f"[{gpu.Name()}] Restore Tessellation Level -> {lvl_name}", tess.SetLevel(lvl_enum)))

    for disp, d_snap in zip(ds.GetDisplays(), backup.get("displays", [])):
        if d_snap["freesync"]["supported"] and d_snap["freesync"]["enabled"] is not None:
            logs.append(_check_result(f"[{disp.Name()}] Restore FreeSync", ds.GetFreeSync(disp).SetEnabled(d_snap["freesync"]["enabled"])))
        if d_snap["gpu_scaling"]["supported"] and d_snap["gpu_scaling"]["enabled"] is not None:
            logs.append(_check_result(f"[{disp.Name()}] Restore GPUScaling", ds.GetGPUScaling(disp).SetEnabled(d_snap["gpu_scaling"]["enabled"])))

    return logs


def with_adlx(fn):
    helper = ADLX.ADLXHelper()
    res = helper.Initialize()
    if res != ADLX.ADLX_RESULT.ADLX_OK:
        raise RuntimeError(f"ADLX Initialize failed: {res}")
    system = None
    try:
        system = helper.GetSystemServices()
        return fn(system)
    finally:
        # Ensure all ADLX COM wrappers are freed before Terminate().
        del system
        gc.collect()
        helper.Terminate()


def main() -> None:
    parser = argparse.ArgumentParser(description="ADLXPybind Low-Latency GPU Tuner")
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("audit", help="Print current ADLX 3D/Display/SAM settings")
    apply_p = sub.add_parser("apply-low-latency", help="Backup current settings & apply low-latency profile")
    apply_p.add_argument(
        "--allow-app-vsync",
        action="store_true",
        help="Use WFVR_OFF_UNLESS_APP_SPECIFIES instead of WFVR_ALWAYS_OFF",
    )
    sub.add_parser("restore", help="Restore settings from baseline_backup.json")
    args = parser.parse_args()

    if args.cmd == "audit":
        print(json.dumps(with_adlx(_snapshot_inside), indent=2))
    elif args.cmd == "apply-low-latency":
        if not BACKUP_PATH.exists():
            snap = with_adlx(_snapshot_inside)
            BACKUP_PATH.write_text(json.dumps(snap, indent=2), encoding="utf-8")
            print(f"Saved baseline backup to {BACKUP_PATH}")
        logs = with_adlx(lambda sys: _apply_low_latency_inside(sys, allow_app_vsync=args.allow_app_vsync))
        for line in logs:
            print(line)
        print("\n=== Post-Apply Audit ===")
        print(json.dumps(with_adlx(_snapshot_inside), indent=2))
    elif args.cmd == "restore":
        if not BACKUP_PATH.exists():
            raise FileNotFoundError(f"No backup found at {BACKUP_PATH}")
        snap = json.loads(BACKUP_PATH.read_text(encoding="utf-8"))
        for line in with_adlx(lambda sys: _restore_inside(sys, snap)):
            print(line)


if __name__ == "__main__":
    main()
