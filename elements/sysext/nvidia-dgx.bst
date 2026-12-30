# Full-fat standalone systemd-sysext for NVIDIA DGX OS workstation workload:
# CUDA 13.5.1 toolkit + math libs, cuDNN 9.29.0, NCCL 2.32.7, Docker, full
# NVIDIA Container Toolkit runtime, DCGM 4.8.0, lshw, nvtop 4.0.0, TuneD 2.29.0.
# Folds all /usr host units, presets, sysusers, tmpfiles, udev, D-Bus, polkit,
# and environment.d directly into the sysext. All /etc defaults ship under
# /usr/share/nvidia-dgx/etc/ and are seeded via tmpfiles.d C rules (zero /etc).
kind: manual

sources:
- kind: local
  path: files/docker
  directory: docker-files
- kind: local
  path: files/nvidia-dgx
  directory: dgx-files

(?):
- arch != 'x86_64':
    (!): NVIDIA DGX requires x86_64

build-depends:
- core/sandbox-tools.bst
- dgx/cuda-core.bst
- dgx/cuda-math-libs.bst
- dgx/cudnn.bst
- dgx/nccl.bst
- bluefin/docker/moby.bst
- bluefin/docker/docker-cli.bst
- bluefin/docker/containerd.bst
- bluefin/docker/runc.bst
- bluefin/docker/compose.bst
- bluefin/docker/buildx.bst
- bluefin-nvidia/nvidia-container-toolkit.bst
- dgx/dcgm.bst
- dgx/lshw.bst
- dgx/nvtop.bst
- dgx/tuned.bst

variables:
  (@): include/sysext-variables.yml
  strip-binaries: ''
  extension: nvidia-dgx
  extension-version: '2026.12.29'
  sysext-id-field: '_any'
  (?):
  - sysext_catalog_mode:
      sysext-id-field: '%{sysext-os-id}'

config:
  install-commands:
  - |
    set -euo pipefail
    root='%{install-root}'
    usr="$root/usr"
    lib="$usr/lib"
    units="$lib/systemd/system"
    licenses="$usr/share/licenses/%{extension}"
    etc_tpl="$usr/share/%{extension}/etc"
    mkdir -p "$usr/bin" "$lib" "$licenses" '%{install-root}%{libdir}' \
      "$lib/extension-release.d" "$etc_tpl"

    # Pre-stripped CUDA Core, CUDA Math Libs, cuDNN and NCCL trees
    cp -a --reflink=auto /usr/lib/cuda "$usr/lib/"
    cp -a /usr/share/licenses/nvidia-dgx/. "$licenses/"
    cp -a /usr/bin/nvcc /usr/bin/cuobjdump /usr/bin/nvdisasm /usr/bin/ptxas /usr/bin/nvlink \
      /usr/bin/compute-sanitizer /usr/bin/cuda-gdb /usr/bin/nvcc.profile "$usr/bin/"
    cp -a /usr/bin/crt "$usr/bin/"
    for so in \
      libcudart.so libcudart.so.13 \
      libcublas.so.13 libcublasLt.so.13 libnvblas.so.13 \
      libcufft.so.12 libcufftw.so.12 \
      libcufile.so.0 libcufile_rdma.so.1 \
      libcupti.so.13 libcurand.so.10 \
      libcusolver.so.12 libcusolverMg.so.12 libcusparse.so.12 \
      libnppc.so.13 libnppial.so.13 libnppicc.so.13 libnppidei.so.13 \
      libnppif.so.13 libnppig.so.13 libnppim.so.13 libnppist.so.13 \
      libnppisu.so.13 libnppitc.so.13 libnpps.so.13 \
      libnvfatbin.so.13 libnvJitLink.so.13 libnvjpeg.so.13 libnvrtc.so.13 libnvtx3interop.so.1 \
      libcudnn.so libcudnn.so.9 \
      libcudnn_adv.so libcudnn_adv.so.9 \
      libcudnn_cnn.so libcudnn_cnn.so.9 \
      libcudnn_engines_precompiled.so libcudnn_engines_precompiled.so.9 \
      libcudnn_engines_runtime_compiled.so libcudnn_engines_runtime_compiled.so.9 \
      libcudnn_engines_tensor_ir.so libcudnn_engines_tensor_ir.so.9 \
      libcudnn_ext.so libcudnn_ext.so.9 \
      libcudnn_graph.so libcudnn_graph.so.9 \
      libcudnn_heuristic.so libcudnn_heuristic.so.9 \
      libcudnn_ops.so libcudnn_ops.so.9 \
      libnccl.so libnccl.so.2
    do
      cp -a "/usr/lib/x86_64-linux-gnu/$so" "%{install-root}%{libdir}/"
    done

    # Docker (built with -ldflags "-s -w")
    install -Dm755 -t "$usr/bin" /usr/bin/docker /usr/bin/dockerd /usr/bin/docker-proxy \
      /usr/bin/containerd /usr/bin/containerd-shim-runc-v2 /usr/bin/ctr /usr/bin/runc
    install -Dm755 -t "$usr/libexec/docker/cli-plugins" \
      /usr/libexec/docker/cli-plugins/docker-compose /usr/libexec/docker/cli-plugins/docker-buildx
    for name in moby docker-cli containerd runc docker-compose docker-buildx; do
      cp -a "/usr/share/licenses/$name" "$licenses/"
    done

    # NVIDIA Container Toolkit runtime and libnvidia-container
    install -Dm755 -t "$usr/bin" /usr/bin/nvidia-ctk /usr/bin/nvidia-cdi-hook \
      /usr/bin/nvidia-container-runtime /usr/bin/nvidia-container-runtime-hook \
      /usr/bin/nvidia-container-cli
    cp -a "%{libdir}"/libnvidia-container.so.1* "%{libdir}"/libnvidia-container-go.so.1* \
      "%{install-root}%{libdir}/"
    for name in nvidia-container-toolkit libnvidia-container; do
      cp -a "%{datadir}/licenses/$name" "$licenses/"
    done

    # DCGM, lshw, and nvtop
    install -Dm755 -t "$usr/bin" /usr/bin/dcgmi /usr/bin/dcgmproftester13 /usr/bin/nv-hostengine \
      /usr/bin/lshw /usr/bin/nvtop
    cp -a "%{libdir}/libdcgm.so.4" "%{libdir}/libdcgm.so.4.8.0" "%{install-root}%{libdir}/"
    mkdir -p "$usr/libexec" "$usr/share"
    cp -a /usr/libexec/datacenter-gpu-manager-4 "$usr/libexec/"
    cp -a /usr/share/datacenter-gpu-manager-4 "$usr/share/"
    cp -a /usr/share/licenses/dcgm /usr/share/licenses/lshw /usr/share/licenses/nvtop "$licenses/"

    # TuneD (pure Python)
    cp -a /usr/lib/tuned "$usr/lib/"
    install -Dm755 -t "$usr/bin" /usr/bin/tuned /usr/bin/tuned-adm /usr/bin/tuned-ppd
    cp -a /usr/share/licenses/tuned "$licenses/"

    # Folded /usr host integration (units, presets, sysusers, tmpfiles, udev, D-Bus, polkit, env)
    install -Dm644 docker-files/docker.service "$units/docker.service"
    install -Dm644 docker-files/docker.socket "$units/docker.socket"
    install -Dm644 docker-files/containerd.service "$units/containerd.service"
    install -Dm644 docker-files/docker-sysusers.conf "$lib/sysusers.d/docker.conf"

    install -Dm644 dgx-files/nvidia-cdi-refresh.service "$units/nvidia-cdi-refresh.service"
    install -Dm644 dgx-files/nvidia-cdi-refresh.path "$units/nvidia-cdi-refresh.path"
    install -Dm644 dgx-files/nvidia-dcgm.service "$units/nvidia-dcgm.service"
    install -Dm644 dgx-files/nvidia-persistenced.service "$units/nvidia-persistenced.service"
    install -Dm644 dgx-files/tuned.service "$units/tuned.service"
    install -Dm644 dgx-files/tuned-ppd.service "$units/tuned-ppd.service"

    install -Dm644 dgx-files/com.redhat.tuned.conf "$usr/share/dbus-1/system.d/com.redhat.tuned.conf"
    install -Dm644 dgx-files/com.redhat.tuned.policy "$usr/share/polkit-1/actions/com.redhat.tuned.policy"

    for unit in docker.service docker.socket containerd.service \
        nvidia-cdi-refresh.service nvidia-cdi-refresh.path \
        nvidia-dcgm.service nvidia-persistenced.service tuned.service tuned-ppd.service; do
      install -Dm644 dgx-files/10-nvidia-dgx.conf "$units/$unit.d/10-nvidia-dgx.conf"
    done
    for unit in docker.service containerd.service; do
      install -Dm644 dgx-files/20-nvidia-dgx-limits.conf "$units/$unit.d/20-nvidia-dgx-limits.conf"
    done
    for unit in nvidia-cdi-refresh.service nvidia-dcgm.service; do
      install -Dm644 dgx-files/20-nvidia-order.conf "$units/$unit.d/20-nvidia-order.conf"
    done
    install -Dm644 dgx-files/20-nvidia-cdi-chardev.conf "$units/nvidia-cdi-refresh.service.d/20-nvidia-cdi-chardev.conf"
    install -Dm644 dgx-files/10-disable-ppd.conf "$units/power-profiles-daemon.service.d/10-nvidia-dgx.conf"
    install -Dm644 dgx-files/20-tuned-conflicts.conf "$units/tuned.service.d/20-tuned-conflicts.conf"

    install -Dm644 dgx-files/80-nvidia-dgx.preset "$lib/systemd/system-preset/80-nvidia-dgx.preset"
    install -Dm644 dgx-files/nvidia-dcgm.sysusers.conf "$lib/sysusers.d/nvidia-dcgm.conf"
    install -Dm644 dgx-files/nvidia-persistenced.sysusers.conf "$lib/sysusers.d/nvidia-persistenced.conf"
    install -Dm644 dgx-files/nvidia-dgx.tmpfiles.conf "$lib/tmpfiles.d/nvidia-dgx.conf"
    install -Dm644 dgx-files/71-nvidia-ctk.rules "$lib/udev/rules.d/71-nvidia-ctk.rules"
    install -Dm644 dgx-files/60-cuda.conf "$lib/environment.d/60-cuda.conf"

    # /etc config templates (seeded via tmpfiles.d C rules, zero /etc inside sysext)
    install -Dm644 dgx-files/99-nv-limits.conf "$etc_tpl/security/limits.d/99-nv-limits.conf"
    install -Dm644 dgx-files/docker-daemon.json "$etc_tpl/docker/daemon.json"
    install -Dm644 dgx-files/nvidia-container-runtime-config.toml "$etc_tpl/nvidia-container-runtime/config.toml"
    install -Dm644 dgx-files/cufile.json "$etc_tpl/cufile.json"
    install -Dm644 dgx-files/active_profile "$etc_tpl/tuned/active_profile"
    install -Dm644 dgx-files/ppd.conf "$etc_tpl/tuned/ppd.conf"
    install -Dm644 dgx-files/ppd_base_profile "$etc_tpl/tuned/ppd_base_profile"
    install -Dm644 dgx-files/tuned-main.conf "$etc_tpl/tuned/tuned-main.conf"

    # extension-release metadata (no IMAGE_ID/IMAGE_VERSION — those match the HOST os-release)
    cat >"$lib/extension-release.d/extension-release.%{extension}" <<EOF
    ID=%{sysext-id-field}
    ARCHITECTURE=%{sysext-arch}
    SYSEXT_SCOPE=system
    SYSEXT_ID=%{extension}
    SYSEXT_VERSION_ID=%{extension-version}
    EXTENSION_RELOAD_MANAGER=1
    EOF
    if [ '%{sysext-id-field}' != '_any' ]; then
      echo "SYSEXT_LEVEL=%{sysext-level}" >>"$lib/extension-release.d/extension-release.%{extension}"
    fi

    # Safety invariants: never shadow /usr/sbin, /usr/lib/os-release, /etc, or host gschemas
    for forbidden in \
      "$root/etc" \
      "$usr/sbin" \
      "$usr/lib/os-release" \
      "$usr/share/glib-2.0/schemas"
    do
      if [ -e "$forbidden" ]; then
        echo "ERROR: Forbidden path in sysext tree: $forbidden" >&2
        exit 1
      fi
    done

    chmod -R u=rwX,go=rX "$usr"
