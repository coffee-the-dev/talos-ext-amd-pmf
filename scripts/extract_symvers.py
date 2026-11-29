#!/usr/bin/env python3
"""Extract exact CONFIG_MODVERSIONS Module.symvers from Talos System.map + vmlinuz."""

import struct
import subprocess
import sys


def load_system_map(path: str) -> dict[str, int]:
    syms: dict[str, int] = {}
    with open(path, "r", encoding="utf-8") as fh:
        for line in fh:
            parts = line.split()
            if len(parts) >= 3 and parts[2].startswith(("__start___k", "__stop___k")):
                syms[parts[2]] = int(parts[0], 16)
    required = (
        "__start___ksymtab",
        "__stop___ksymtab",
        "__start___ksymtab_gpl",
        "__stop___ksymtab_gpl",
        "__start___kcrctab",
        "__start___kcrctab_gpl",
    )
    for name in required:
        if name not in syms:
            raise RuntimeError(f"missing required symbol {name} in {path}")
    return syms


def extract_vmlinux_elf(vmlinuz_path: str) -> bytes:
    with open(vmlinuz_path, "rb") as fh:
        data = fh.read()
    pos = 0
    while True:
        idx = data.find(b"\x28\xb5\x2f\xfd", pos)
        if idx < 0:
            break
        proc = subprocess.run(
            ["zstd", "-dc"],
            input=data[idx:],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            check=False,
        )
        if proc.stdout[:4] == b"\x7fELF":
            return proc.stdout
        pos = idx + 1
    raise RuntimeError(f"failed to extract zstd-compressed ELF vmlinux from {vmlinuz_path}")


def main() -> None:
    if len(sys.argv) != 4:
        print(f"usage: {sys.argv[0]} <System.map> <vmlinuz> <out Module.symvers>", file=sys.stderr)
        sys.exit(2)
    sysmap_path, vmlinuz_path, out_path = sys.argv[1:4]
    syms = load_system_map(sysmap_path)
    vmlinux = extract_vmlinux_elf(vmlinuz_path)

    (e_phoff,) = struct.unpack_from("<Q", vmlinux, 32)
    e_phentsize, e_phnum = struct.unpack_from("<HH", vmlinux, 54)
    segs: list[tuple[int, int, int]] = []
    for i in range(e_phnum):
        p_type, _flags, p_offset, p_vaddr, _paddr, p_filesz, _memsz, _align = struct.unpack_from(
            "<IIQQQQQQ", vmlinux, e_phoff + i * e_phentsize
        )
        if p_type == 1:  # PT_LOAD
            segs.append((p_vaddr, p_vaddr + p_filesz, p_offset))

    def v2off(va: int) -> int:
        for start, end, off in segs:
            if start <= va < end:
                return off + (va - start)
        raise KeyError(f"unmapped vaddr {hex(va)}")

    def read_cstr(va: int) -> str:
        off = v2off(va)
        return vmlinux[off : vmlinux.index(b"\x00", off)].decode("utf-8")

    rows: list[str] = []
    for suffix, export_type in (("", "EXPORT_SYMBOL"), ("_gpl", "EXPORT_SYMBOL_GPL")):
        ks_start = syms[f"__start___ksymtab{suffix}"]
        ks_stop = syms[f"__stop___ksymtab{suffix}"]
        kc_start = syms[f"__start___kcrctab{suffix}"]
        count = (ks_stop - ks_start) // 12
        ks_off = v2off(ks_start)
        kc_off = v2off(kc_start)
        for i in range(count):
            _val_rel, name_rel, ns_rel = struct.unpack_from("<iii", vmlinux, ks_off + i * 12)
            (crc,) = struct.unpack_from("<I", vmlinux, kc_off + i * 4)
            name = read_cstr((ks_start + i * 12 + 4) + name_rel)
            ns = read_cstr((ks_start + i * 12 + 8) + ns_rel) if ns_rel != 0 else ""
            if ns:
                rows.append(f"0x{crc:08x}\t{name}\tvmlinux\t{export_type}\t{ns}\n")
            else:
                rows.append(f"0x{crc:08x}\t{name}\tvmlinux\t{export_type}\t\n")

    with open(out_path, "w", encoding="utf-8") as out:
        out.writelines(rows)
    print(f"Wrote {len(rows)} exact kernel symbols to {out_path}")


if __name__ == "__main__":
    main()
