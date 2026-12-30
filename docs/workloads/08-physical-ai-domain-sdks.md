---
title: Physical AI, Robotics & BioNeMo
section: Hero Workloads
description: "Entry points for NVIDIA Isaac Sim 6.0, Isaac Lab 3.1, Cosmos world-model curation, GR00T robotics foundation models, and BioNeMo using rootless Podman."
order: 18
runme:
  version: v3
skipPrompts: true
---

# Physical AI, Robotics & BioNeMo

Beyond LLM and tabular workloads, Project Bluefin workstations can launch NVIDIA's full Physical AI and scientific stack — **Isaac Sim 6.0**, **Isaac Lab 3.1**, **Cosmos**, **GR00T**, and **BioNeMo** — cleanly isolated via **Podman + CDI**.

## Verify Domain SDK Container Manifests (CI)

```bash {"name":"domain-sdks-ci-manifests","tag":"ci,domain-sdks","interactive":"false"}
for img in \
  nvcr.io/nvidia/isaac-sim:6.0.0 \
  nvcr.io/nvidia/isaac-lab:3.1.0 \
  nvcr.io/nvidia/cosmos/cosmos-curator:2.0.1 \
  nvcr.io/nvidia/clara/bionemo-framework:2.7; do
  skopeo inspect --raw "docker://${img}" >/dev/null
  echo "OK: ${img}"
done
```

## Single-GPU Readiness Check

Isaac Sim, Isaac Lab, Cosmos, and BioNeMo images are multi-gigabyte downloads. Run this lightweight readiness probe first to confirm CDI GPU access and driver visibility:

```bash {"name":"domain-sdks-gpu-smoke","tag":"gpu-smoke,domain-sdks","interactive":"false"}
podman run --rm --device nvidia.com/gpu=all \
  nvcr.io/nvidia/cuda:13.5.1-base-ubuntu26.04 \
  nvidia-smi --query-gpu=name,memory.total,compute_cap,driver_version --format=csv,noheader
```

## NVIDIA Isaac Sim 6.0 (Headless)

Accept NVIDIA's Omniverse EULA explicitly when starting Isaac Sim containers:

```bash {"name":"isaac-sim-headless","tag":"domain-sdks","excludeFromRunAll":"true","interactive":"true"}
mkdir -p "$HOME/.local/share/isaac-sim/cache" "$HOME/.local/share/isaac-sim/data"
podman run --rm -it --device nvidia.com/gpu=all \
  --network=host \
  -e ACCEPT_EULA=Y \
  -e PRIVACY_CONSENT=Y \
  -v "$HOME/.local/share/isaac-sim/cache":/root/.cache/ov \
  -v "$HOME/.local/share/isaac-sim/data":/root/.local/share/ov/data \
  nvcr.io/nvidia/isaac-sim:6.0.0 \
  ./runheadless.sh
```

> **Tip**
>
> For GUI sessions on Wayland desktops, prefer headless WebRTC streaming or verify Vulkan ICD access inside the container before forwarding display sockets.

## NVIDIA Isaac Lab 3.1 (RL Robot Policy Training)

**Isaac Lab** layers massively parallel reinforcement-learning environments, dexterous manipulation benchmarks, and policy training on top of Isaac Sim:

```bash {"name":"isaac-lab-shell","tag":"domain-sdks","excludeFromRunAll":"true","interactive":"true"}
mkdir -p "$HOME/isaac-lab-workspace"
podman run --rm -it --device nvidia.com/gpu=all \
  --network=host --ipc=host \
  -e ACCEPT_EULA=Y \
  -e PRIVACY_CONSENT=Y \
  -v "$HOME/isaac-lab-workspace":/workspace/host \
  nvcr.io/nvidia/isaac-lab:3.1.0 bash
```

## NVIDIA Cosmos (World Models & Synthetic Data Curation)

Pair **NVIDIA Cosmos** with Isaac Lab and GR00T to curate synthetic video datasets, filter physical edge cases, and generate training rollouts for embodied AI policies:

```bash {"name":"cosmos-curator-shell","tag":"domain-sdks","excludeFromRunAll":"true","interactive":"true"}
mkdir -p "$HOME/cosmos-workspace"
podman run --rm -it --device nvidia.com/gpu=all \
  --ipc=host \
  -v "$HOME/cosmos-workspace":/workspace -w /workspace \
  nvcr.io/nvidia/cosmos/cosmos-curator:2.0.1 bash
```

## NVIDIA GR00T Robotics Workflows

NVIDIA GR00T foundation models combine PyTorch training/fine-tuning with Isaac Sim and Isaac Lab evaluation. Use the PyTorch workflow in [PyTorch, Unsloth, GRPO & NeMo](03-pytorch-finetuning-nemo.md) alongside Isaac Lab above, or launch a GR00T workspace container:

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
- [NVIDIA Isaac Lab Documentation](https://isaac-sim.github.io/IsaacLab/)
- [NVIDIA Cosmos Documentation](https://docs.nvidia.com/cosmos/)
- [NVIDIA BioNeMo Framework Documentation](https://docs.nvidia.com/bionemo-framework/latest/)
- [NVIDIA DGX Playbooks](https://github.com/NVIDIA/dgx-spark-playbooks)
