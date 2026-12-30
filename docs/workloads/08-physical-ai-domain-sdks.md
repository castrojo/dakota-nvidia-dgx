---
title: Physical AI, Robotics & BioNeMo
section: Hero Workloads
description: Entry points for NVIDIA Isaac Sim, GR00T robotics foundation models, and BioNeMo life-sciences frameworks using rootless Podman.
order: 18
runme:
  version: v3
skipPrompts: true
---

# Physical AI, Robotics & BioNeMo

Beyond LLM and tabular workloads, Project Bluefin workstations can launch NVIDIA's domain simulation and scientific foundation-model containers — **Isaac Sim**, **GR00T**, and **BioNeMo** — cleanly isolated via **Podman + CDI**.

## Verify Domain SDK Container Manifests (CI)

```bash {"name":"domain-sdks-ci-manifests","tag":"ci,domain-sdks","interactive":"false"}
for img in \
  nvcr.io/nvidia/isaac-sim:5.1.0 \
  nvcr.io/nvidia/clara/bionemo-framework:2.7; do
  skopeo inspect --raw "docker://${img}" >/dev/null
  echo "OK: ${img}"
done
```

## Single-GPU Readiness Check

Isaac Sim and BioNeMo images are multi-gigabyte downloads. Run this lightweight readiness probe first to confirm CDI GPU access and driver visibility:

```bash {"name":"domain-sdks-gpu-smoke","tag":"gpu-smoke,domain-sdks","interactive":"false"}
podman run --rm --device nvidia.com/gpu=all \
  nvcr.io/nvidia/cuda:13.5.1-base-ubuntu26.04 \
  nvidia-smi --query-gpu=name,memory.total,compute_cap,driver_version --format=csv,noheader
```

## NVIDIA Isaac Sim (Headless)

Accept NVIDIA's Omniverse EULA explicitly when starting Isaac Sim containers:

```bash {"name":"isaac-sim-headless","tag":"domain-sdks","excludeFromRunAll":"true","interactive":"true"}
mkdir -p "$HOME/.local/share/isaac-sim/cache" "$HOME/.local/share/isaac-sim/data"
podman run --rm -it --device nvidia.com/gpu=all \
  --network=host \
  -e ACCEPT_EULA=Y \
  -e PRIVACY_CONSENT=Y \
  -v "$HOME/.local/share/isaac-sim/cache":/root/.cache/ov \
  -v "$HOME/.local/share/isaac-sim/data":/root/.local/share/ov/data \
  nvcr.io/nvidia/isaac-sim:5.1.0 \
  ./runheadless.sh
```

> **Tip**
>
> For GUI sessions on Wayland desktops, prefer headless WebRTC streaming or verify Vulkan ICD access inside the container before forwarding display sockets.

## NVIDIA GR00T Robotics Workflows

NVIDIA GR00T foundation models combine PyTorch training/fine-tuning with Isaac Sim evaluation. Use the PyTorch workflow in [PyTorch, Fine-Tuning & NeMo](03-pytorch-finetuning-nemo.md) alongside Isaac Sim above, or launch a GR00T workspace container:

```bash {"name":"groot-workspace-shell","tag":"domain-sdks","excludeFromRunAll":"true","interactive":"true"}
mkdir -p "$HOME/groot-workspace"
podman run --rm -it --device nvidia.com/gpu=all \
  --ipc=host \
  -v "$HOME/groot-workspace":/workspace -w /workspace \
  nvcr.io/nvidia/pytorch:26.12-py3 bash
# Inside container (first run):
# git clone https://github.com/NVIDIA/Isaac-GR00T.git
```

## NVIDIA BioNeMo Framework

```bash {"name":"bionemo-shell","tag":"domain-sdks","excludeFromRunAll":"true","interactive":"true"}
podman run --rm -it --device nvidia.com/gpu=all \
  --ipc=host \
  -v "$PWD":/workspace -w /workspace \
  nvcr.io/nvidia/clara/bionemo-framework:2.7 bash
```

## Further Reading

- [NVIDIA Isaac Sim Documentation](https://docs.isaacsim.omniverse.nvidia.com/latest/)
- [NVIDIA BioNeMo Framework Documentation](https://docs.nvidia.com/bionemo-framework/latest/)
- [NVIDIA DGX Playbooks](https://github.com/NVIDIA/dgx-spark-playbooks)
