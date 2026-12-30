---
title: Software Stack
section: Overview & Platform
description: "Components shipped in the nvidia-dgx and openshell sysexts, filesystem layout, and systemd units."
order: 2
runme:
  version: v3
skipPrompts: true
---

# Software Stack

## `nvidia-dgx` Sysext

| Component | Version | Primary Binaries / Libraries |
| --- | --- | --- |
| **CUDA Toolkit & Math Libs** | `13.5.1` | `nvcc`, `ptxas`, `nvlink`, `cuobjdump`, `nvdisasm`, `compute-sanitizer`, `libcudart.so.13`, `libcublas*.so.13`, `libcufft*.so.12`, `libcurand.so.10`, `libcusolver*.so.12`, `libcusparse.so.12`, `libnvrtc.so.13`, `libnvJitLink.so.13`, `libcupti.so.13` |
| **GPUDirect Storage (GDS) Lib** | `1.20.1.14` | `libcufile.so.0`, `libcufile_rdma.so.1` |
| **cuDNN** | `9.29.0` | `libcudnn*.so.9` |
| **NCCL** | `2.32.7` | `libnccl.so.2`, `nccl.pc` |
| **NVIDIA Container Toolkit** | `v1.20.3` | `nvidia-ctk`, `nvidia-cdi-hook`, `nvidia-container-runtime`, `nvidia-container-cli`, `libnvidia-container.so.1` (`1.20.2`) |
| **DCGM** | `4.8.0` | `dcgmi`, `nv-hostengine`, `dcgmproftester13`, `libdcgm.so.4` |
| **MIG Partition Editor** | `v0.15.2` | `nvidia-mig-parted`, `/usr/share/nvidia-mig-manager/config-default.yaml` |
| **TuneD** | `2.29.0` | `tuned`, `tuned-adm`, `tuned-ppd` |
| **Utilities** | `4.0.0` / `T.00.07` | `nvtop`, `lshw`, `nvidia-dgx-status` |
| **Offline Docs & Runbooks** | `VERSION` | `/usr/share/doc/nvidia-dgx/index.html`, `/usr/share/doc/nvidia-dgx/runbooks/` |

For `cuda-gdb`, `libnpp`, `libnvjpeg`, or Nsight tools, run `nvcr.io/nvidia/cuda:13.5.1-devel-ubuntu26.04` via rootless Podman + CDI.

## `openshell` Sysext

[**OpenShell**](https://github.com/ai-openshell/openshell) is packaged as a companion sysext (`openshell.raw`, `component:openshell`) with independent `updatectl` updates.

| Component | Version | Path |
| --- | --- | --- |
| **CLI** | `v0.1.12` | `/usr/bin/openshell` |
| **Gateway** | `v0.1.12` | `/usr/bin/openshell-gateway`, `/usr/lib/systemd/user/openshell-gateway.service` |
| **Policy Prover** | `v0.1.12` | `/usr/bin/openshell-prover` |
| **Podman Driver** | `v0.1.12` | `/usr/libexec/openshell/openshell-driver-podman` |
| **Integration Files** | `VERSION` | `/usr/libexec/openshell/openshell-gateway-register`, `/usr/lib/systemd/user-preset/80-openshell.preset`, `/usr/share/openshell-gateway/gateway.toml.default` |

**CNCF projects in this stack:** OpenShell (Sandbox), CDI (Container Device Interface), Prometheus (Graduated), and OpenTelemetry (Incubating).

## Quick Tool Verification

```bash {"name":"stack-verify-tools","tag":"sysext-smoke,stack","interactive":"false"}
for cmd in nvcc nvidia-ctk dcgmi nvtop lshw nvidia-mig-parted tuned-adm nvidia-dgx-status openshell openshell-gateway openshell-prover; do
  command -v "$cmd" >/dev/null || { echo "MISSING: $cmd" >&2; exit 1; }
done
nvcc --version | head -n 4
nvidia-ctk --version
openshell --version
```

## Filesystem Layout

Both sysexts live strictly under `/usr`. Mutable `/etc` defaults are seeded once via `systemd-tmpfiles` `C` rules (local edits persist across upgrades).

| Path | Role |
| --- | --- |
| `/usr/lib/cuda` | CUDA 13.5.1 toolkit, headers, math libs, cuDNN, NCCL, `pkg-config` |
| `/usr/lib/environment.d/60-cuda.conf` | `CUDA_HOME`, `CUDA_PATH`, `CUDAToolkit_ROOT`, `PATH`, `PKG_CONFIG_PATH` |
| `/usr/lib/udev/rules.d/71-nvidia-ctk.rules` | NVIDIA char device symlinks on driver load |
| `/usr/lib/systemd/system-preset/80-nvidia-dgx.preset` | Enables CDI refresh, DCGM, persistenced, and TuneD units |
| `/usr/lib/tmpfiles.d/nvidia-dgx.conf` | Creates `/var/log/nvidia-dcgm`, `/run/tuned`; seeds `/etc/{security/limits.d/99-nv-limits.conf,profile.d/cuda.sh,nvidia-container-runtime/config.toml,cufile.json,tuned/*}` |
| `/usr/lib/sysusers.d/nvidia-{dcgm,persistenced}.conf` | Unprivileged service accounts |
| `/usr/share/ublue-os/homebrew/preinstall.d/nvidia-dgx.Brewfile` | Preinstalls `llmman` and `runme` |
| `/usr/share/nvidia-dgx/quadlets/dcgm-exporter.container` | Rootless Podman Quadlet for Prometheus DCGM metrics |
| `/usr/share/licenses/{nvidia-dgx,openshell}/` | Component licenses and third-party notices |

## Systemd Units

| Unit | Scope | Purpose |
| --- | --- | --- |
| `nvidia-cdi-refresh.path` / `.service` | system | Regenerates `/var/run/cdi/nvidia.yaml` on driver/toolkit changes |
| `nvidia-dcgm.service` | system | Runs `nv-hostengine` as `nvidia-dcgm` |
| `nvidia-persistenced.service` | system | Keeps GPU device state initialized |
| `tuned.service` / `tuned-ppd.service` | system | Applies `dakota-nvidia-workstation` and replaces `power-profiles-daemon` |
| `openshell-gateway.service` | user | Runs local OpenShell gateway on `https://127.0.0.1:17670` |
