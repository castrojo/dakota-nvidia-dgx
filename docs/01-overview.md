---
title: Overview
section: Overview & Platform
description: "NVIDIA DGX userspace stack and OpenShell signed systemd-sysexts for Project Bluefin."
order: 1
runme:
  version: v3
skipPrompts: true
---

# NVIDIA DGX Stack on Project Bluefin

**dakota-nvidia-dgx** ships two signed, read-only `systemd-sysext` DDIs (EROFS + `dm-verity`) for **Project Bluefin** (`x86-64`): `nvidia-dgx` (CUDA/cuDNN/NCCL/CTK/DCGM/MIG/TuneD) and `openshell`.

## Architecture

| Layer | Delivered By | Contents |
| --- | --- | --- |
| **Host OS** | `dakota-nvidia` / `dakota-nvidia-gaming` (`bootc`) | Signed open NVIDIA kernel modules, GL/Vulkan userspace, Wayland KMS, Podman, `systemd-boot` |
| **DGX Sysext** | `nvidia-dgx.raw` (`component:nvidia-dgx`) | CUDA 13.5.1, cuDNN 9.29.0, NCCL 2.32.7, NVIDIA Container Toolkit v1.20.3, DCGM 4.8.0, GDS `libcufile` 1.20, `nvidia-mig-parted` v0.15.2, TuneD 2.29.0 + `tuned-ppd`, `nvtop` 4.0.0, `lshw`, `llmman` + `runme` Brewfile, offline docs |
| **OpenShell Sysext** | `openshell.raw` (`component:openshell`) | `openshell`, `openshell-gateway`, `openshell-prover`, `openshell-driver-podman` (`v0.1.12`), user systemd unit, default Podman config |
| **Userspace** | Podman + CDI, Flatpak, Homebrew | NGC/CUDA/vLLM/PyTorch containers & Quadlets, GUI apps, CLI tools |

## Verify Your Workstation

```bash {"name":"overview-status","tag":"sysext-smoke,overview","interactive":"false"}
nvidia-dgx-status
```

```bash {"name":"overview-cuda-podman","tag":"gpu-smoke,overview","interactive":"false"}
podman run --rm --device nvidia.com/gpu=all \
  nvcr.io/nvidia/cuda:13.5.1-base-ubuntu26.04 nvidia-smi
```

```bash {"name":"overview-verify-images","tag":"ci,overview","interactive":"false"}
skopeo inspect --raw docker://nvcr.io/nvidia/cuda:13.5.1-base-ubuntu26.04 >/dev/null
echo "Verified nvcr.io/nvidia/cuda:13.5.1-base-ubuntu26.04"
```
