# talos-ext-amd-pmf

Out-of-tree Talos Linux `v1.14.7` (`6.18.65-talos`) system extension providing:

- **`amd-pmf.ko`** — mainline Linux `6.18.65` AMD Platform Management Framework driver (`ACPI AMDI0105`, exposes `/sys/firmware/acpi/platform_profile`).
- **`ryzen_smu.ko`** — pinned [`amkillam/ryzen_smu`](https://github.com/amkillam/ryzen_smu) with explicit AMD Strix Halo (`PCI 1022:1507`, Family `0x1A` Model `0x70`) SMU mailbox support.

## ABI & Reproducibility

- Built with the exact Talos `v1.14.7` toolchain (`ghcr.io/siderolabs/tools:v1.14.0-12-g5959f76` + `ghcr.io/siderolabs/llvm:v1.14.0-12-g5959f76`, `clang 22.1.8` / `LLD 22.1.8`, `LLVM=1`).
- Exact `CONFIG_MODVERSIONS=y` `Module.symvers` CRCs are extracted directly from `ghcr.io/siderolabs/kernel:v1.14.0-66-ga1a4897` (`/boot/vmlinuz` + `/boot/System.map`).
- All external downloads (`linux-6.18.65.tar.xz`, Talos `config-amd64`, `ryzen_smu`) are SHA256-verified.

## Build

```sh
make build-ext
make push-ext
make push-installer
```

## Talos Machine Config (`strix-0`)

Because out-of-tree modules are unsigned against Talos's ephemeral build key, the custom `metal-installer` image strips `module.sig_enforce` and boots with `module.sig_enforce=0` alongside the existing Strix Halo kernel args and official extensions.

```yaml
machine:
  install:
    image: ghcr.io/coffee-the-dev/talos-strix-installer:v1.14.7
  kernel:
    modules:
      - name: amd-pmf
  sysfs:
    firmware.acpi.platform_profile: performance
    bus/pci/devices/0000:c2:00.0/power_dpm_force_performance_level: high
```
