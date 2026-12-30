---
title: Software Stack
section: Overview & Platform
description: Exact component versions shipped inside the nvidia-dgx sysext, what stays on the host, and what lives in containers.
order: 2
runme:
  version: v3
skipPrompts: true
---

# Software Stack

The `nvidia-dgx` sysext targets parity with the workstation-relevant components of **NVIDIA DGX OS 8.1.1 / BaseOS 10.1** while staying under GitHub Releases' 2 GiB single-asset limit.

## Sysext Component Inventory

| Component | Version | Primary Binaries / Libraries | Purpose |
| --- | --- | --- | --- |
| **CUDA Toolkit & Math Libs** | `13.5.1` | `nvcc`, `ptxas`, `nvlink`, `cuobjdump`, `nvdisasm`, `compute-sanitizer`, `libcudart.so.13`, `libcublas.so.13`, `libcublasLt.so.13`, `libcufft.so.12`, `libcurand.so.10`, `libcusolver.so.12`, `libcusparse.so.12`, `libnvrtc.so.13`, `libnvJitLink.so.13`, `libcupti.so.13` | GPU compiler toolchain and core linear algebra / FFT / solver libraries |
| **GPUDirect Storage (GDS) Lib** | `1.20.1.14` | `libcufile.so.0`, `libcufile_rdma.so.1`, `/etc/cufile.json` template | Userspace `cuFile` library for direct GPU-storage I/O |
| **cuDNN** | `9.29.0` | `libcudnn*.so.9` (ops, graph, cnn, adv, heuristic, engines, ext) | Deep neural network acceleration primitives |
| **NCCL** | `2.32.7` | `libnccl.so.2`, `nccl.pc` | Collective communication library |
| **NVIDIA Container Toolkit** | `v1.20.3` | `nvidia-ctk`, `nvidia-cdi-hook`, `nvidia-container-runtime`, `nvidia-container-cli`, `libnvidia-container.so.1` (`1.20.2`) | CDI spec generation and container GPU hooks for Podman |
| **DCGM** | `4.8.0` | `dcgmi`, `nv-hostengine`, `dcgmproftester13`, `libdcgm.so.4` | GPU health checks, diagnostics, and telemetry daemon |
| **MIG Partition Editor** | `v0.15.2` | `nvidia-mig-parted`, `/usr/share/nvidia-mig-manager/config-default.yaml` | Declarative Multi-Instance GPU (MIG) partitioning |
| **TuneD** | `2.29.0` | `tuned`, `tuned-adm`, `tuned-ppd`, `nvidia-base`, `dakota-nvidia-workstation`, `nvidia-workstation-performance`, `nvidia-low-latency` | Composable kernel/sysctl tuning with GNOME Power Modes bridge |
| **Monitoring & Inventory** | `4.0.0` / `T.00.07` | `nvtop`, `lshw`, `nvidia-dgx-status` | Live GPU monitor, hardware topology, and stack health summary |
| **Offline Docs & Runbooks** | Matches `VERSION` | `/usr/share/doc/nvidia-dgx/index.html`, `/usr/share/doc/nvidia-dgx/runbooks/` | Self-contained searchable web guide and Runme-executable Markdown notebooks |

## Quick Tool Verification

```bash {"name":"stack-verify-tools","tag":"sysext-smoke,stack","interactive":"false"}
for cmd in nvcc nvidia-ctk dcgmi nvtop lshw nvidia-mig-parted tuned-adm nvidia-dgx-status; do
  command -v "$cmd" >/dev/null || { echo "MISSING: $cmd" >&2; exit 1; }
done
nvcc --version | head -n 4
nvidia-ctk --version
```

## Filesystem Layout & Host Integration

Everything inside the sysext lives strictly under `/usr`. Mutable `/etc` configuration templates are staged under `/usr/share/nvidia-dgx/etc/` and copied into `/etc` only if missing via `systemd-tmpfiles` `C` rules.

| Path | Role |
| --- | --- |
| `/usr/lib/cuda` | CUDA 13.5.1 toolkit, headers, math libraries, cuDNN, NCCL, and `pkg-config` files |
| `/usr/lib/environment.d/60-cuda.conf` | Sets `CUDA_HOME`, `CUDA_PATH`, `CUDAToolkit_ROOT`, `PATH`, and `PKG_CONFIG_PATH` |
| `/usr/lib/udev/rules.d/71-nvidia-ctk.rules` | Creates NVIDIA char device symlinks on driver load |
| `/usr/lib/systemd/system-preset/80-nvidia-dgx.preset` | Preset enabling CDI refresh, DCGM, persistenced, and TuneD units |
| `/usr/lib/tmpfiles.d/nvidia-dgx.conf` | Seeds `/etc` config templates and creates `/var/log/nvidia-dcgm` and `/run/tuned` |
| `/usr/lib/sysusers.d/nvidia-{dcgm,persistenced}.conf` | Creates unprivileged service accounts |
| `/usr/share/ublue-os/homebrew/preinstall.d/nvidia-dgx.Brewfile` | NVIDIA-only Homebrew preinstall drop-in that installs `llmman` and `runme` |
| `/usr/share/nvidia-dgx/quadlets/dcgm-exporter.container` | Ready-to-use rootless Podman Quadlet for Prometheus DCGM metrics |
| `/usr/share/nvidia-mig-manager/config-default.yaml` | Default declarative MIG partition profiles for `nvidia-mig-parted` |
| `/usr/share/doc/nvidia-dgx/runbooks/` | Runnable Markdown notebooks for `runme` |
| `/usr/share/licenses/nvidia-dgx/` | Third-party and NVIDIA component licenses |

### Seeded `/etc` Configuration Templates

Because `tmpfiles.d` `C` rules never overwrite existing files, your local customizations survive sysext upgrades:

- `/etc/security/limits.d/99-nv-limits.conf` — raises `nofile` limits to `500000`.
- `/etc/profile.d/cuda.sh` — exports CUDA environment variables for SSH and TTY login shells.
- `/etc/nvidia-container-runtime/config.toml` — defaults to `mode = "auto"` (prefers CDI).
- `/etc/cufile.json` — default GDS configuration with PCI P2PDMA and compatibility mode enabled.
- `/etc/tuned/active_profile`, `ppd.conf`, `ppd_base_profile`, `tuned-main.conf` — configures TuneD and GNOME Power Mode mapping.

### Systemd Units

| Unit | Purpose |
| --- | --- |
| `nvidia-cdi-refresh.path` / `.service` | Watches driver/toolkit changes and regenerates `/var/run/cdi/nvidia.yaml` |
| `nvidia-dcgm.service` | Runs `nv-hostengine` under the `nvidia-dcgm` service account |
| `nvidia-persistenced.service` | Keeps NVIDIA device state initialized for fast CUDA/container startup |
| `tuned.service` / `tuned-ppd.service` | Applies `dakota-nvidia-workstation` and replaces `power-profiles-daemon` |

## Intentionally Omitted Components

To keep the signed DDI fast to download, verifiable under `dm-verity`, and under GitHub Releases' 2 GiB cap, the following components are left to containers or Homebrew:

| Component | Why It Lives Outside the Sysext | Recommended Path on Project Bluefin |
| --- | --- | --- |
| **Container Engine** | Project Bluefin standardizes on daemonless, rootless containers | Use rootless **Podman + CDI** and **Podman Quadlets** |
| **`libnpp`, `libnvjpeg`, `cuda-gdb`** | Heavy SDK extras that push the DDI past 2 GiB | Use `nvcr.io/nvidia/cuda:13.5.1-devel-ubuntu24.04` with Podman + CDI |
| **Nsight Systems / Compute, TensorRT, DLFW** | Multi-gigabyte developer and framework bundles | Pull official containers from `nvcr.io` |
| **GDRCopy** | Requires out-of-tree `gdrdrv` kernel module | Not required for standard workstation CUDA/Podman workflows |
| **DOCA-OFED, NVSM, IPMI/Redfish, `/raid`, `cachefilesd`, `kdump`** | Rack-mount DGX server appliance stack | Project Bluefin focuses on developer workstations and preserves measured boot |
