#!/usr/bin/env python3
"""Strict ABI, struct module size, and UND symbol verification for built .ko files."""

import subprocess
import sys


def section_size(ko_path: str, section: str) -> str:
    out = subprocess.check_output(["readelf", "-WS", ko_path], text=True)
    for line in out.splitlines():
        parts = line.split()
        # Format: [Nr] Name Type Address Off Size ...
        for i, tok in enumerate(parts):
            if tok == section and i + 4 < len(parts):
                return parts[i + 4]
    raise RuntimeError(f"section {section} not found in {ko_path}")


def main() -> None:
    if len(sys.argv) < 5:
        print("usage: verify_ko.py <kernel_release> <ref.ko> <Module.symvers> <mod1.ko> ...", file=sys.stderr)
        sys.exit(2)
    kernel_release, ref_ko, symvers_path, *modules = sys.argv[1:]
    want_vermagic = f"{kernel_release} SMP preempt mod_unload modversions "
    ref_sz = section_size(ref_ko, ".gnu.linkonce.this_module")
    print(f"Reference Talos struct module size ({ref_ko}): 0x{ref_sz}")

    vmlinux_syms: dict[str, str] = {}
    with open(symvers_path, "r", encoding="utf-8") as fh:
        for line in fh:
            parts = line.rstrip("\n").split("\t")
            if len(parts) >= 2:
                vmlinux_syms[parts[1]] = parts[0]

    for ko in modules:
        mod_sz = section_size(ko, ".gnu.linkonce.this_module")
        print(f"=== {ko}: struct module size 0x{mod_sz} (expected 0x{ref_sz}) ===")
        if mod_sz != ref_sz:
            raise RuntimeError(f"{ko}: struct module size 0x{mod_sz} != 0x{ref_sz}")

        vermagic = subprocess.check_output(["modinfo", "-F", "vermagic", ko], text=True).rstrip("\n")
        if vermagic != want_vermagic:
            raise RuntimeError(f"{ko}: vermagic {vermagic!r} != {want_vermagic!r}")

        und_out = subprocess.check_output(["nm", "-u", ko], text=True)
        und_syms = [line.split()[-1] for line in und_out.splitlines() if line.strip()]
        missing = [s for s in und_syms if s not in vmlinux_syms]
        if missing:
            raise RuntimeError(f"{ko}: unresolved symbols not in vmlinux Module.symvers: {missing}")

        modvers = subprocess.check_output(["modprobe", "--dump-modversions", ko], text=True)
        crcs = dict(line.split("\t")[::-1] for line in modvers.splitlines() if "\t" in line)
        if crcs.get("module_layout") != vmlinux_syms["module_layout"]:
            raise RuntimeError(f"{ko}: module_layout CRC mismatch: {crcs.get('module_layout')} != {vmlinux_syms['module_layout']}")
        for sym in und_syms:
            if sym in crcs and crcs[sym] != vmlinux_syms[sym]:
                raise RuntimeError(f"{ko}: CRC mismatch for {sym}: {crcs[sym]} != {vmlinux_syms[sym]}")

        print(f"PASS {ko}: vermagic OK, struct module 0x{mod_sz} OK, all {len(und_syms)} UND symbols & CRCs verified against vmlinux")


if __name__ == "__main__":
    main()
