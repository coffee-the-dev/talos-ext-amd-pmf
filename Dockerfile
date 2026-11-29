ARG TOOLS_IMAGE=ghcr.io/siderolabs/tools:v1.14.0-12-g5959f76
ARG LLVM_IMAGE=ghcr.io/siderolabs/llvm:v1.14.0-12-g5959f76
ARG KERNEL_IMAGE=ghcr.io/siderolabs/kernel:v1.14.0-66-ga1a4897

FROM ${KERNEL_IMAGE} AS kernel
FROM ${LLVM_IMAGE} AS llvm

FROM ${TOOLS_IMAGE} AS builder

ARG LINUX_VERSION=6.18.65
ARG LINUX_SHA256=c92606f956f09dc50b5a0e2af9e86763fce27ada1647de97f8d1ac8cfc95801d
ARG PKGS_REF=v1.14.0-66-ga1a4897
ARG CONFIG_SHA256=81a41cd103ad056edaafc13d56f2d0f034bd70517070965f168149767a065230
ARG RYZEN_SMU_REV=d2983668300dd2a598e5a7dc40e71ce0678cc270
ARG RYZEN_SMU_SHA256=a8652895271b69ee5ba9c414fff62f82681a8b2c48a7b185f3fd966006ec22c5
ARG KERNEL_RELEASE=6.18.65-talos

COPY --from=llvm / /
COPY --from=kernel /boot/vmlinuz /boot/System.map /kernel-boot/
COPY --from=kernel /usr/lib/modules/6.18.65-talos/kernel/drivers/acpi/ac.ko /kernel-boot/ref.ko
COPY scripts/extract_symvers.py /scripts/extract_symvers.py
COPY src/pmf-stubs.c /scripts/pmf-stubs.c

SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

RUN clang --version && ld.lld --version && \
    mkdir -p /src /build/ryzen_smu /out/rootfs/usr/lib/modules/${KERNEL_RELEASE}/extra && \
    curl -fsSL "https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-${LINUX_VERSION}.tar.xz" -o /tmp/linux.tar.xz && \
    echo "${LINUX_SHA256}  /tmp/linux.tar.xz" | sha256sum -c - && \
    tar -xJf /tmp/linux.tar.xz --strip-components=1 -C /src && \
    rm -f /tmp/linux.tar.xz && \
    curl -fsSL "https://raw.githubusercontent.com/siderolabs/pkgs/${PKGS_REF}/kernel/build/config-amd64" -o /src/.config && \
    echo "${CONFIG_SHA256}  /src/.config" | sha256sum -c - && \
    curl -fsSL "https://github.com/amkillam/ryzen_smu/archive/${RYZEN_SMU_REV}.tar.gz" -o /tmp/ryzen_smu.tar.gz && \
    echo "${RYZEN_SMU_SHA256}  /tmp/ryzen_smu.tar.gz" | sha256sum -c - && \
    tar -xzf /tmp/ryzen_smu.tar.gz --strip-components=1 -C /build/ryzen_smu && \
    rm -f /tmp/ryzen_smu.tar.gz

RUN python3 /scripts/extract_symvers.py /kernel-boot/System.map /kernel-boot/vmlinuz /src/Module.symvers && \
    make -C /src ARCH=x86 LLVM=1 CONFIG_SHELL=/bin/bash -j"$(nproc)" olddefconfig modules_prepare && \
    test "$(cat /src/include/config/kernel.release)" = "${KERNEL_RELEASE}"

RUN mkdir -p /build/amd-pmf && \
    cp /src/drivers/platform/x86/amd/pmf/*.c /src/drivers/platform/x86/amd/pmf/*.h /build/amd-pmf/ && \
    cp /scripts/pmf-stubs.c /build/amd-pmf/pmf-stubs.c && \
    printf 'obj-m := amd-pmf.o\namd-pmf-y := core.o acpi.o sps.o auto-mode.o cnqf.o pmf-stubs.o\n' > /build/amd-pmf/Kbuild && \
    make -C /src M=/build/amd-pmf CONFIG_MODULE_SIG_ALL=n ARCH=x86 LLVM=1 CONFIG_SHELL=/bin/bash KBUILD_MODPOST_WARN=0 -j"$(nproc)" modules && \
    make -C /src M=/build/ryzen_smu CONFIG_MODULE_SIG_ALL=n ARCH=x86 LLVM=1 CONFIG_SHELL=/bin/bash KBUILD_MODPOST_WARN=0 -j"$(nproc)" modules && \
    llvm-strip --strip-debug /build/amd-pmf/amd-pmf.ko /build/ryzen_smu/ryzen_smu.ko && \
    cp /build/amd-pmf/amd-pmf.ko /out/rootfs/usr/lib/modules/${KERNEL_RELEASE}/extra/amd-pmf.ko && \
    cp /build/ryzen_smu/ryzen_smu.ko /out/rootfs/usr/lib/modules/${KERNEL_RELEASE}/extra/ryzen_smu.ko

# Strict ABI, struct module size, symbol resolution, modalias, and CRC verification
RUN REF_SZ="$(readelf -WS /kernel-boot/ref.ko | awk '$2==".gnu.linkonce.this_module"{print $6}')" && \
    echo "Reference Talos struct module size: 0x${REF_SZ}" && \
    test -n "${REF_SZ}" && \
    for mod in amd-pmf ryzen_smu; do \
      ko="/out/rootfs/usr/lib/modules/${KERNEL_RELEASE}/extra/${mod}.ko"; \
      MOD_SZ="$(readelf -WS "${ko}" | awk '$2==".gnu.linkonce.this_module"{print $6}')"; \
      echo "=== ${mod}.ko struct module size: 0x${MOD_SZ} (expected 0x${REF_SZ}) ==="; \
      test "${MOD_SZ}" = "${REF_SZ}"; \
      modinfo "${ko}"; \
      modinfo -F vermagic "${ko}" | grep -qx "${KERNEL_RELEASE} SMP preempt mod_unload modversions "; \
      python3 -c 'import sys, subprocess; syms = {l.split("\t")[1] for l in open("/src/Module.symvers")}; out = subprocess.check_output(["nm", "-u", sys.argv[1]], text=True); missing = [l.split()[-1] for l in out.splitlines() if l.strip() and l.split()[-1] not in syms]; assert not missing, f"missing symbols in {sys.argv[1]}: {missing}"; print(f"All {len(out.splitlines())} UND symbols in {sys.argv[1]} resolved in vmlinux Module.symvers")' "${ko}"; \
      modprobe --dump-modversions "${ko}" | head -n 10; \
      modprobe --dump-modversions "${ko}" | grep -q $'\tmodule_layout$'; \
    done && \
    modinfo -F alias "/out/rootfs/usr/lib/modules/${KERNEL_RELEASE}/extra/amd-pmf.ko" | grep -qx 'acpi\*:AMDI0105:\*' && \
    modinfo -F alias "/out/rootfs/usr/lib/modules/${KERNEL_RELEASE}/extra/ryzen_smu.ko" | grep -q 'pci:v00001022d00001507'

FROM scratch
LABEL org.opencontainers.image.source="https://github.com/coffee-the-dev/talos-ext-amd-pmf"
COPY manifest.yaml /manifest.yaml
COPY --from=builder /out/rootfs /rootfs
