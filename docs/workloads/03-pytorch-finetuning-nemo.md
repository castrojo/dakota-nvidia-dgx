---
title: PyTorch, Unsloth, GRPO & NeMo
section: Hero Workloads
description: "Single-GPU fine-tuning and RLVR/GRPO post-training with Unsloth Studio, PyTorch BF16/FP16 benchmarking, JupyterLab, and enterprise NVIDIA NeMo in rootless Podman."
order: 13
runme:
  version: v3
skipPrompts: true
---

# PyTorch, Unsloth, GRPO & NeMo

For single-GPU workstation fine-tuning, **Unsloth** and **Unsloth Studio** are the fastest default choice (lower VRAM usage via custom Triton kernels plus an integrated web UI for LoRA, QLoRA, VLM, and GRPO/RLVR post-training). **NVIDIA's NGC PyTorch** container anchors general deep learning, and **NeMo** serves enterprise multi-node and TensorRT-LLM export pipelines.

## Verify Container Manifests & Quadlet Syntax (CI)

```bash {"name":"pytorch-ci-manifests","tag":"ci,pytorch","interactive":"false"}
for img in \
  nvcr.io/nvidia/pytorch:26.12-py3 \
  docker.io/unsloth/unsloth:latest \
  nvcr.io/nvidia/nemo:26.12; do
  skopeo inspect --raw "docker://${img}" >/dev/null
  echo "OK: ${img}"
done
```

Validate the Unsloth Studio Podman Quadlet unit:

```bash {"name":"unsloth-quadlet-dryrun","tag":"ci,pytorch","interactive":"false"}
if [ ! -x /usr/libexec/podman/quadlet ]; then
  echo "quadlet binary not present; skipping dryrun"
  exit 0
fi
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/unsloth-studio.container" <<'EOF'
[Unit]
Description=Unsloth Studio Fine-Tuning & GRPO Web UI
After=network-online.target

[Container]
Image=docker.io/unsloth/unsloth:latest
AddDevice=nvidia.com/gpu=all
PodmanArgs=--ipc=host --ulimit memlock=-1 --ulimit stack=67108864
PublishPort=127.0.0.1:8000:8000
PublishPort=127.0.0.1:8888:8888
Volume=%h/unsloth-workspace:/workspace
Volume=%h/.cache/huggingface:/workspace/.cache/huggingface
Volume=unsloth-studio:/opt/unsloth-studio

[Service]
Restart=on-failure

[Install]
WantedBy=default.target
EOF
XDG_CONFIG_HOME="$tmp" QUADLET_UNIT_DIRS="$tmp" /usr/libexec/podman/quadlet --user --dryrun >/dev/null
echo "Unsloth Studio Quadlet dry-run OK"
```

## Single-GPU Smoke Test (CUDA, cuDNN & BF16 GEMM)

```bash {"name":"pytorch-gpu-smoke","tag":"gpu-smoke,pytorch","interactive":"false"}
podman run --rm -i --device nvidia.com/gpu=all --ipc=host \
  nvcr.io/nvidia/pytorch:26.12-py3 \
  python3 - <<'EOF'
import time, torch
assert torch.cuda.is_available(), "CUDA not available"
print("PyTorch:", torch.__version__, "CUDA:", torch.version.cuda, "cuDNN:", torch.backends.cudnn.version())
print("GPU:", torch.cuda.get_device_name(0))
dtype = torch.bfloat16 if torch.cuda.is_bf16_supported() else torch.float16
a = torch.randn(2048, 2048, device="cuda", dtype=dtype)
b = torch.randn(2048, 2048, device="cuda", dtype=dtype)
torch.cuda.synchronize()
t0 = time.perf_counter()
c = a @ b
torch.cuda.synchronize()
dt = (time.perf_counter() - t0) * 1000
print(f"{dtype} 2048x2048 matmul OK in {dt:.2f} ms (shape={tuple(c.shape)})")
EOF
```

## Unsloth Studio (Primary Single-GPU Fine-Tuning UI)

The official `docker.io/unsloth/unsloth:latest` image bundles PyTorch, `bitsandbytes`, `peft`, `trl`, custom Triton kernels, JupyterLab (`8888`), and **Unsloth Studio** (`8000`). Install it as a persistent rootless Podman Quadlet:

```bash {"name":"unsloth-install-quadlet","tag":"pytorch","excludeFromRunAll":"true","interactive":"false"}
mkdir -p "$HOME/unsloth-workspace" "$HOME/.cache/huggingface" "$HOME/.config/containers/systemd"
cat > "$HOME/.config/containers/systemd/unsloth-studio.container" <<'EOF'
[Unit]
Description=Unsloth Studio Fine-Tuning & GRPO Web UI
After=network-online.target

[Container]
Image=docker.io/unsloth/unsloth:latest
AddDevice=nvidia.com/gpu=all
PodmanArgs=--ipc=host --ulimit memlock=-1 --ulimit stack=67108864
PublishPort=127.0.0.1:8000:8000
PublishPort=127.0.0.1:8888:8888
Volume=%h/unsloth-workspace:/workspace
Volume=%h/.cache/huggingface:/workspace/.cache/huggingface
Volume=unsloth-studio:/opt/unsloth-studio

[Service]
Restart=on-failure

[Install]
WantedBy=default.target
EOF
systemctl --user daemon-reload
systemctl --user enable --now unsloth-studio.service
echo "Unsloth Studio: http://127.0.0.1:8000 | JupyterLab: http://127.0.0.1:8888"
echo "Check first-run generated login password with:"
echo "  journalctl --user -u unsloth-studio.service -n 50 --no-pager"
```

## GRPO / RLVR & QLoRA Post-Training

**GRPO (Group Relative Policy Optimization)** with verifiable rewards (RLVR) has largely replaced PPO for single-GPU reasoning post-training because it drops the separate critic/reward model. Unsloth supports both **text LLMs** and **VLMs** in 4-bit QLoRA with long-context RL memory optimizations.

Verify Unsloth and TRL's `GRPOTrainer` inside the container:

```bash {"name":"unsloth-grpo-example","tag":"pytorch","excludeFromRunAll":"true","interactive":"false"}
mkdir -p "$HOME/.cache/huggingface"
podman run --rm -i --device nvidia.com/gpu=all --ipc=host \
  --ulimit memlock=-1 --ulimit stack=67108864 \
  -v "$HOME/.cache/huggingface":/workspace/.cache/huggingface \
  docker.io/unsloth/unsloth:latest \
  python3 - <<'EOF'
import torch
import unsloth
from trl import GRPOConfig, GRPOTrainer
print("Unsloth:", unsloth.__version__, "CUDA:", torch.cuda.is_available(), "GPU:", torch.cuda.get_device_name(0))
print("GRPOTrainer ready:", GRPOTrainer.__name__, "GRPOConfig:", GRPOConfig.__name__)
EOF
```

## Interactive NGC PyTorch JupyterLab Session

```bash {"name":"pytorch-jupyterlab","tag":"pytorch","excludeFromRunAll":"true","interactive":"false"}
podman run --rm --device nvidia.com/gpu=all \
  --ipc=host \
  -p 8888:8888 \
  -v "$PWD":/workspace -w /workspace \
  nvcr.io/nvidia/pytorch:26.12-py3 \
  jupyter lab --ip=0.0.0.0 --port=8888 --no-browser --allow-root
```

## NVIDIA NeMo Framework (Enterprise & Export Pipelines)

> **Info**
>
> **When to pick NeMo vs. Unsloth:** On a single desktop GPU, **Unsloth** is faster to set up and uses significantly less VRAM for LoRA, QLoRA, VLM, and GRPO workflows. Reach for **NVIDIA NeMo** when targeting multi-node pretraining, large-scale data curation, or production pipelines that export directly to NVIDIA NIM and TensorRT-LLM.

```bash {"name":"nemo-interactive-shell","tag":"pytorch","excludeFromRunAll":"true","interactive":"true"}
podman run --rm -it --device nvidia.com/gpu=all \
  --ipc=host \
  -v "$PWD":/workspace -w /workspace \
  nvcr.io/nvidia/nemo:26.12 bash
```

## Further Reading

- [Unsloth Documentation & GRPO Guides](https://docs.unsloth.ai/)
- [NVIDIA PyTorch Container Release Notes](https://docs.nvidia.com/deeplearning/frameworks/pytorch-release-notes/index.html)
- [NVIDIA NeMo Framework User Guide](https://docs.nvidia.com/nemo-framework/user-guide/latest/overview.html)
