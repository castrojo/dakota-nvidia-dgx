---
title: Overview
section: Overview & Platform
description: "The NVIDIA DGX OS 8 workstation stack on Project Bluefin: CUDA, cuDNN, NCCL, Podman CDI, DCGM, TuneD, and Runme-verified workloads."
order: 1
runme:
  version: v3
skipPrompts: true
---

# NVIDIA DGX Stack on Project Bluefin

The **dakota-nvidia-dgx** system extension packages the core userspace AI compute, container GPU passthrough, telemetry, and tuning components corresponding to **NVIDIA DGX OS 8.1.1 (BaseOS 10.1)** as a signed, read-only `systemd-sysext` (EROFS + `dm-verity`) for **Project Bluefin** (`x86-64`).

Every command and container image in this guide is built for a modern cloud-native workstation — rootless **Podman + CDI**, **Podman Quadlets**, **Homebrew**, **Flatpak**, and executable **Runme** notebooks verified continuously in CI.

## Three-Layer Architecture

Project Bluefin separates kernel drivers, host compute libraries, and application environments into three independent layers:

| Layer | Delivered By | What Lives Here |
| --- | --- | --- |
| **Host OS** | `dakota-nvidia` / `dakota-nvidia-gaming` (`bootc`) | Prebuilt signed R620 open NVIDIA kernel modules, GL/Vulkan userspace, Wayland KMS, Podman, `systemd-boot`, `fwupd`, NetworkManager |
| **DGX Sysext** | `nvidia-dgx.raw` (`systemd-sysext` + `dm-verity`) | CUDA 13.5.1, cuDNN 9.29.0, NCCL 2.32.7, NVIDIA Container Toolkit v1.20.3, DCGM 4.8.0, GDS `libcufile` 1.20, MIG Partition Editor `v0.15.2`, TuneD 2.29.0 + `tuned-ppd`, `nvtop` 4.0.0, `lshw`, `llmman` + `runme` preinstall Brewfile, systemd integration, and this offline documentation |
| **Userspace** | Podman + CDI, Flatpak, Homebrew | NGC/CUDA/PyTorch/vLLM containers and Quadlets via Podman, GUI apps via Bazaar/Flatpak, CLI tools via Homebrew |

> **Info**
>
> All GPU kernel modules stay in the signed host `bootc` image. This sysext never ships kernel modules, never writes into `/etc`, never shadows `/usr/sbin` or `/usr/lib/os-release`, and leaves your desktop shell schemas untouched.

## Cloud-Native Workstation Design

- **Rootless GPU containers:** **Podman + CDI** exposes GPUs safely to containers with no root daemon and no privileged group membership.
- **Independent, signed updates:** OS and driver updates arrive as prebuilt `bootc` images (`sudo bootc upgrade`), while the DGX toolkit updates independently via signed `systemd-sysupdate` DDIs (`sudo updatectl update component:nvidia-dgx`).
- **Built-in rollback:** Both the host image (`sudo bootc rollback`) and the sysext (`InstancesMax=2`) retain the previous working version automatically.
- **Developer ergonomics:** TuneD integrates directly with GNOME Quick Settings via `tuned-ppd`, `llmman` and `runme` install automatically via Homebrew, and this documentation opens offline from the command menu.

## Verify Your Workstation

If you opened this guide from **NVidia Documentation** in the desktop menu, the `nvidia-dgx` sysext is already installed and active with no relogin required. Open a new terminal (or run `source /etc/profile.d/cuda.sh` in an already-open shell) and run:

```bash {"name":"overview-status","tag":"sysext-smoke,overview","interactive":"false"}
nvidia-dgx-status
```

Verify that rootless Podman can access your GPU via CDI:

```bash {"name":"overview-cuda-podman","tag":"gpu-smoke,overview","interactive":"false"}
podman run --rm --device nvidia.com/gpu=all \
  nvcr.io/nvidia/cuda:13.5.1-base-ubuntu26.04 nvidia-smi
```

Check that the base CUDA container manifest resolves upstream (no GPU required):

```bash {"name":"overview-verify-images","tag":"ci,overview","interactive":"false"}
skopeo inspect --raw docker://nvcr.io/nvidia/cuda:13.5.1-base-ubuntu26.04 >/dev/null
echo "Verified nvcr.io/nvidia/cuda:13.5.1-base-ubuntu26.04"
```

## Where to Go Next

- Review exact versions and omitted components in [Software Stack](02-software-stack.md).
- Run rootless GPU containers, NGC images, and Quadlets in [Containers & Podman](03-containers-podman.md).
- Compile and diagnose directly on the host in [Bare-Metal CUDA & GPUs](04-bare-metal-cuda-and-gpus.md).
- Explore single-GPU **Hero Workloads** covering NVIDIA's entire portfolio in [Workload Catalog](workloads/00-workload-catalog.md).
- Run and validate any code block automatically with [Testing with Runme](10-testing-with-runme.md).
- Tune system performance with [TuneD & Performance](06-tuned-and-performance.md).
- Manage updates, firmware, networking, and offline transfers in [Software & Updates](07-software-and-updates.md).
- Provision another machine or inspect installer actions in [Installation & Removal](08-install-and-removal.md).
- For upstream platform documentation, see the [NVIDIA DGX OS 8 User Guide](https://docs.nvidia.com/baseos/dgx-os-8-user-guide/) and [NGC Catalog User Guide](https://docs.nvidia.com/ngc/latest/ngc-catalog-user-guide.html).
