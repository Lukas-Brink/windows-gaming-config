"""Patch and validate an exported AMI SCEWIN NVRAM script for MSI A520M-A PRO + Ryzen 7 5700X3D."""

from __future__ import annotations

import argparse
import os
import re
import sys
from dataclasses import dataclass


@dataclass(frozen=True)
class OptionRule:
    question: str
    token: str
    option_prefix: str
    label: str


@dataclass(frozen=True)
class ValueRule:
    question: str
    token: str
    value: str
    label: str


# Always-safe CPU, Data Fabric, Bus, and Security-Latency optimizations.
# Note: SVM Mode (E4) and IOMMU (DF/2D6) are intentionally left enabled/auto by default
# so WSL2, Docker, and VMs work out of the box unless --disable-svm is passed.
BASE_OPTION_RULES: list[OptionRule] = [
    OptionRule("DF Cstates", "7032", "[00]", "DF Cstates -> Disabled"),
    OptionRule("Global C-state Control", "12", "[01]", "Global C-state Control (CBS) -> Enabled"),
    OptionRule("Global C-state Control", "2A11", "[01]", "Global C-state Control (OC1) -> Enabled"),
    OptionRule("Global C-state Control", "2ACE", "[01]", "Global C-state Control (OC2) -> Enabled"),
    OptionRule("Global C-state Control", "2B51", "[01]", "Global C-state Control (OC3) -> Enabled"),
    OptionRule("CPPC", "7033", "[01]", "CPPC (CBS) -> Enabled"),
    OptionRule("CPPC", "F7", "[01]", "CPPC (OC) -> Enabled"),
    OptionRule("CPPC Preferred Cores", "7034", "[00]", "CPPC Preferred Cores (CBS) -> Disabled"),
    OptionRule("CPPC Preferred Cores", "F8", "[00]", "CPPC Preferred Cores (OC) -> Disabled"),
    OptionRule("TSME", "7026", "[00]", "TSME (CBS) -> Disabled"),
    OptionRule("TSME", "2A54", "[00]", "TSME (OC1) -> Disabled"),
    OptionRule("TSME", "2B06", "[00]", "TSME (OC2) -> Disabled"),
    OptionRule("TSME", "2B89", "[00]", "TSME (OC3) -> Disabled"),
    OptionRule("SMEE", "0F", "[00]", "SMEE -> Disable"),
    OptionRule("SB Clock Spread Spectrum", "2C8", "[00]", "SB Clock Spread Spectrum -> Disabled"),
    OptionRule("Re-Size BAR Support", "2BDD", "[01]", "Re-Size BAR Support -> Enabled"),
    OptionRule("Above 4G memory/Crypto Currency mining", "9F", "[01]", "Above 4G Decoding -> Enabled"),
    OptionRule("ASPM Support", "1EE", "[00]", "ASPM Support -> Disabled"),
]

# DDR4-3200 (1600 MHz FCLK 1:1:1) stability & latency optimizations.
# Applied when A-XMP (or manual DDR4-3200/3600 OC) is active: caps the unstable 3600 XMP
# bin at rock-solid DDR4-3200 / 1600 MHz FCLK while preserving Gear Down and clean VDDP/VDDG.
MEMORY_OPTION_RULES: list[OptionRule] = [
    OptionRule("Memory Clock Speed", "63", "[30]", "Memory Clock Speed -> 1600MHz (DDR4-3200)"),
    OptionRule("DRAM Frequency", "2A1B", "[30]", "DRAM Frequency (OC1) -> DDR4-3200"),
    OptionRule("FCLK Frequency", "F4", "[0D]", "FCLK Frequency (CBS) -> 1600MHz"),
    OptionRule("FCLK Frequency", "2A19", "[0D]", "FCLK Frequency (OC1) -> 1600MHz"),
    OptionRule("UCLK DIV1 MODE", "F6", "[01]", "UCLK DIV1 MODE (CBS) -> UCLK==MEMCLK"),
    OptionRule("UCLK DIV1 MODE", "2A1A", "[01]", "UCLK DIV1 MODE (OC1) -> UCLK==MEMCLK"),
    OptionRule("UCLK DIV1 MODE", "2AD4", "[01]", "UCLK DIV1 MODE (OC2) -> UCLK==MEMCLK"),
    OptionRule("UCLK DIV1 MODE", "2B57", "[01]", "UCLK DIV1 MODE (OC3) -> UCLK==MEMCLK"),
    OptionRule("Gear Down Mode", "94", "[01]", "Gear Down Mode -> Enabled"),
    OptionRule("Gear Down Mode", "2A51", "[01]", "Gear Down Mode (OC1) -> Enabled"),
    OptionRule("Gear Down Mode", "2B03", "[01]", "Gear Down Mode (OC2) -> Enabled"),
    OptionRule("Gear Down Mode", "2B86", "[01]", "Gear Down Mode (OC3) -> Enabled"),
    OptionRule("Power Down Enable", "95", "[FF]", "Power Down Enable (CBS) -> Auto"),
    OptionRule("Power Down Enable", "2A53", "[FF]", "Power Down Enable (OC1) -> Auto"),
    OptionRule("Power Down Enable", "2B05", "[FF]", "Power Down Enable (OC2) -> Auto"),
    OptionRule("Power Down Enable", "2B88", "[FF]", "Power Down Enable (OC3) -> Auto"),
    OptionRule("VDDP Voltage Control", "F7", "[01]", "VDDP Voltage Control -> Manual"),
    OptionRule("VDDG Voltage Control", "F9", "[01]", "VDDG Voltage Control -> Manual"),
]

MEMORY_VALUE_RULES: list[ValueRule] = [
    ValueRule("VDDP Voltage", "F8", "<900>", "VDDP Voltage -> 900 mV (0.900 V)"),
    ValueRule("VDDG Voltage", "FA", "<950>", "VDDG Voltage -> 950 mV (0.950 V)"),
]

SVM_DISABLE_RULES: list[OptionRule] = [
    OptionRule("SVM Mode", "E4", "[00]", "SVM Mode -> Disabled"),
]

FAST_BOOT_ENABLE = OptionRule("Memory Fast Boot", "C7", "[01]", "Memory Fast Boot -> Enabled")
FAST_BOOT_DISABLE = OptionRule("Memory Fast Boot", "C7", "[00]", "Memory Fast Boot -> Disabled (clean retrain)")


def parse_block_meta(block: str) -> tuple[str, str, str]:
    """Return (Setup Question, Token, Offset) for an active NVRAM block."""
    mq = re.search(r"^Setup Question\s*=\s*(.+)$", block, re.M)
    mt = re.search(r"^Token\s*=\s*(\S+)", block, re.M)
    mo = re.search(r"^Offset\s*=\s*(\S+)", block, re.M)
    return (
        mq.group(1).strip() if mq else "",
        mt.group(1).strip() if mt else "",
        mo.group(1).strip() if mo else "",
    )


def get_selected_option(block: str) -> str:
    """Extract the currently selected '*' option text from a block."""
    for ln in block.splitlines():
        if ln.startswith("Options\t="):
            val = ln.split("=", 1)[1].strip()
            if val.startswith("*"):
                return val.split("//", 1)[0].strip()
        elif ln.lstrip(" \t").startswith("*"):
            return ln.lstrip(" \t").split("//", 1)[0].strip()
    return ""


def get_value(block: str) -> str:
    """Extract the Value field from a block."""
    m = re.search(r"^Value\s*=\s*(.+)$", block, re.M)
    return m.group(1).split("//", 1)[0].strip() if m else ""


def detect_xmp_active(blocks: list[str], newline: str) -> tuple[bool, str]:
    """Check whether A-XMP or >=3200 MT/s memory OC is currently active in the NVRAM dump."""
    xmp_sel = ""
    freq_val = ""
    dram_freq = ""
    fclk_sel = ""
    for b in blocks:
        lines = b.split(newline)
        if not lines or lines[0].lstrip().startswith("//"):
            continue
        q, tok, _ = parse_block_meta(b)
        if q == "A-XMP" and tok == "C4":
            xmp_sel = get_selected_option(b)
        elif q == "Adjusted DRAM Frequency Value" and tok == "F6":
            freq_val = get_value(b)
        elif q == "DRAM Frequency" and tok == "2A1B":
            dram_freq = get_selected_option(b)
        elif q == "FCLK Frequency" and tok == "F4":
            fclk_sel = get_selected_option(b)
    is_active = (
        ("Profile" in xmp_sel)
        or any(s in dram_freq for s in ("3200", "3333", "3466", "3600"))
        or any(s in freq_val for s in ("3200", "3333", "3466", "3600"))
    )
    detail = (
        f"A-XMP={xmp_sel or 'unknown'}, DRAM={dram_freq or 'unknown'}, "
        f"FCLK={fclk_sel or 'unknown'}, AdjustedDRAM={freq_val or 'unknown'}"
    )
    return is_active, detail


def set_block_option(block: str, newline: str, want_prefix: str) -> tuple[str, bool, bool]:
    """Move '*' to the option starting with want_prefix. Returns (new_block, found, changed)."""
    lines = block.split(newline)
    out_lines: list[str] = []
    in_opts = False
    found = False
    for ln in lines:
        if ln.startswith("Options\t="):
            in_opts = True
            prefix, rest = ln.split("=", 1)
            rest_no_star = rest.lstrip("*")
            if rest_no_star.startswith(want_prefix):
                out_lines.append(f"{prefix}=*{rest_no_star}")
                found = True
            else:
                out_lines.append(f"{prefix}={rest_no_star}")
        elif in_opts and (ln.startswith(" ") or ln.startswith("\t")):
            stripped = ln.lstrip(" \t")
            indent = ln[: len(ln) - len(stripped)]
            no_star = stripped.lstrip("*")
            if no_star.startswith(want_prefix):
                out_lines.append(f"{indent}*{no_star}")
                found = True
            else:
                out_lines.append(f"{indent}{no_star}")
        else:
            in_opts = False
            out_lines.append(ln)
    new_block = newline.join(out_lines)
    return new_block, found, (new_block != block)


def set_block_value(block: str, newline: str, want_value: str) -> tuple[str, bool, bool]:
    """Update the Value= line in a block. Returns (new_block, found, changed)."""
    lines = block.split(newline)
    out_lines: list[str] = []
    found = False
    for ln in lines:
        if ln.startswith("Value\t="):
            out_lines.append(f"Value\t={want_value}")
            found = True
        else:
            out_lines.append(ln)
    new_block = newline.join(out_lines)
    return new_block, found, (new_block != block)


def validate_modified_blocks(blocks: list[str], newline: str, modified_indices: set[int]) -> list[str]:
    """Verify every modified Options block has exactly one '*' selection."""
    errs: list[str] = []
    for idx in sorted(modified_indices):
        b = blocks[idx]
        lines = b.split(newline)
        in_opts = False
        stars = 0
        opt_count = 0
        for ln in lines:
            if ln.startswith("Options\t="):
                in_opts = True
                opt_count += 1
                if ln.split("=", 1)[1].startswith("*"):
                    stars += 1
            elif in_opts and (ln.startswith(" ") or ln.startswith("\t")):
                opt_count += 1
                if ln.lstrip(" \t").startswith("*"):
                    stars += 1
            else:
                in_opts = False
        if opt_count > 0 and stars != 1:
            q, tok, _ = parse_block_meta(b)
            errs.append(f"[{tok}] {q}: expected 1 '*' selection, found {stars}")
    return errs


def apply_rules(
    blocks: list[str],
    newline: str,
    opt_rules: list[OptionRule],
    val_rules: list[ValueRule],
) -> tuple[list[str], set[int], list[str], list[str]]:
    """Apply option and value rules. Returns (blocks, modified_indices, changes, warnings)."""
    opt_map = {(r.question, r.token): r for r in opt_rules}
    val_map = {(r.question, r.token): r for r in val_rules}
    matched: set[tuple[str, str]] = set()
    modified_indices: set[int] = set()
    changes: list[str] = []
    warnings: list[str] = []

    new_blocks = list(blocks)
    for idx, b in enumerate(blocks):
        lines = b.split(newline)
        if not lines or lines[0].lstrip().startswith("//"):
            continue
        q, tok, _ = parse_block_meta(b)
        key = (q, tok)
        if key in opt_map:
            rule = opt_map[key]
            matched.add(key)
            nb, found, changed = set_block_option(b, newline, rule.option_prefix)
            if not found:
                warnings.append(f"Option {rule.option_prefix} not found for [{tok}] {q}")
            elif changed:
                new_blocks[idx] = nb
                modified_indices.add(idx)
                changes.append(rule.label)
        elif key in val_map:
            rule = val_map[key]
            matched.add(key)
            nb, found, changed = set_block_value(b, newline, rule.value)
            if not found:
                warnings.append(f"Value line not found for [{tok}] {q}")
            elif changed:
                new_blocks[idx] = nb
                modified_indices.add(idx)
                changes.append(rule.label)

    for key in set(opt_map) | set(val_map):
        if key not in matched:
            warnings.append(f"Setting not found in NVRAM dump: [{key[1]}] {key[0]}")

    return new_blocks, modified_indices, changes, warnings


def main() -> int:
    parser = argparse.ArgumentParser(description="Patch exported SCEWIN NVRAM script.")
    parser.add_argument("--input", required=True, help="Path to exported nvram.txt")
    parser.add_argument("--output", required=True, help="Path to write patched nvram.txt")
    parser.add_argument("--skip-memory", action="store_true", help="Skip DDR4-3200 stability/voltage tweaks")
    parser.add_argument("--disable-svm", action="store_true", help="Disable SVM Mode (virtualization)")
    parser.add_argument("--retrain-memory", action="store_true", help="Force Memory Fast Boot = Disabled")
    parser.add_argument("--dry-run", action="store_true", help="Analyze without writing output")
    args = parser.parse_args()

    # SCEWIN exports contain single-byte extended characters (latin-1); preserve exact bytes on round-trip.
    with open(args.input, "r", encoding="latin-1", newline="") as f:
        raw = f.read()

    newline = "\r\n" if "\r\n" in raw else "\n"
    blocks = raw.split(newline + newline)

    is_xmp_active, xmp_detail = detect_xmp_active(blocks, newline)
    print(f"Detected memory state: {xmp_detail}")

    opt_rules = list(BASE_OPTION_RULES)
    val_rules: list[ValueRule] = []
    mem_applied = False

    if args.disable_svm:
        opt_rules.extend(SVM_DISABLE_RULES)

    if args.skip_memory:
        print("Skipping memory stability/latency tweaks (--skip-memory).")
    elif is_xmp_active:
        opt_rules.extend(MEMORY_OPTION_RULES)
        val_rules.extend(MEMORY_VALUE_RULES)
        mem_applied = True
    else:
        print(
            "WARNING: A-XMP (or manual DDR4-3200+ OC) is NOT active in this export. "
            "Skipping DDR4-3200 frequency/voltage tweaks to avoid a failed POST. "
            "Enable A-XMP Profile 1 in MSI Click BIOS first, then re-run Apply-Bios.bat."
        )

    new_blocks, mod_idx, changes, warnings = apply_rules(blocks, newline, opt_rules, val_rules)

    # Set Memory Fast Boot: disable for one clean retrain if memory frequency/voltages changed
    # or --retrain-memory was passed; otherwise keep Enabled once memory is tuned.
    if mem_applied or args.retrain_memory:
        mem_changed = any(
            any(
                k in ch
                for k in (
                    "Memory Clock",
                    "DRAM Frequency",
                    "FCLK",
                    "UCLK",
                    "VDDP",
                    "VDDG",
                    "Power Down",
                    "Gear Down",
                )
            )
            for ch in changes
        )
        fb_rule = FAST_BOOT_DISABLE if (args.retrain_memory or mem_changed) else FAST_BOOT_ENABLE
        new_blocks, fb_idx, fb_changes, fb_warns = apply_rules(new_blocks, newline, [fb_rule], [])
        mod_idx |= fb_idx
        changes.extend(fb_changes)
        warnings.extend(fb_warns)

    val_errs = validate_modified_blocks(new_blocks, newline, mod_idx)
    if val_errs:
        for e in val_errs:
            print(f"VALIDATION ERROR: {e}", file=sys.stderr)
        return 2

    for w in warnings:
        print(f"WARN: {w}")

    if not changes:
        print("NO_CHANGES: All target BIOS settings are already applied.")
        return 10

    print(f"Applied {len(changes)} change(s):")
    for ch in changes:
        print(f"  * {ch}")

    if not args.dry_run:
        os.makedirs(os.path.dirname(os.path.abspath(args.output)), exist_ok=True)
        with open(args.output, "w", encoding="latin-1", newline="") as f:
            f.write((newline + newline).join(new_blocks))
        print(f"Wrote patched NVRAM script to: {args.output}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
