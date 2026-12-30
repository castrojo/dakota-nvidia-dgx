---
title: PyTorch, Fine-Tuning & NeMo
section: Hero Workloads
description: Single-GPU deep learning training, BF16/FP16 GEMM benchmarking, LoRA/QLoRA fine-tuning, JupyterLab, and NVIDIA NeMo in rootless Podman.
order: 13
runme:
  version: v3
skipPrompts: true
---

# PyTorch, Fine-Tuning & NeMo

NVIDIA's NGC PyTorch and NeMo containers bundle CUDA, cuDNN, cuBLAS, FlashAttention, and Transformer Engine tuned for modern NVIDIA GPUs.

## Verify Container Manifests (CI)

```bash {"name":"pytorch-ci-manifests","tag":"ci,pytorch","interactive":"false"}
for img in \
  nvcr.io/nvidia/pytorch:26.12-py3 \
  nvcr.io/nvidia/nemo:26.12; do
  skopeo inspect --raw "docker://${img}" >/dev/null
  echo "OK: ${img}"
done
```

## Single-GPU Smoke Test (CUDA, cuDNN & BF16 GEMM)

```bash {"name":"pytorch-gpu-smoke","tag":"gpu-smoke,pytorch","interactive":"false"}
podman run --rm --device nvidia.com/gpu=all --ipc=host \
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

## Interactive JupyterLab Session

```bash {"name":"pytorch-jupyterlab","tag":"pytorch","excludeFromRunAll":"true","interactive":"false"}
podman run --rm -it --device nvidia.com/gpu=all \
  --ipc=host \
  -p 8888:8888 \
  -v "$PWD":/workspace -w /workspace \
  nvcr.io/nvidia/pytorch:26.12-py3 \
  jupyter lab --ip=0.0.0.0 --port=8888 --no-browser --allow-root
```

## Single-GPU LoRA / QLoRA Fine-Tuning Tips

For single-GPU workstations (16–24 GB VRAM), combine:

- **4-bit QLoRA** (`bitsandbytes` / `peft`) or **Unsloth** kernels to reduce base-weight VRAM.
- **Gradient checkpointing** and **micro-batch size 1–2** with gradient accumulation.
- **`bf16=True`** on Ampere/Ada/Hopper/Blackwell GPUs for stable training.

Install lightweight fine-tuning libraries inside a running PyTorch container shell:

```bash {"name":"pytorch-finetune-shell","tag":"pytorch","excludeFromRunAll":"true","interactive":"true"}
podman run --rm -it --device nvidia.com/gpu=all \
  --ipc=host \
  -v "$PWD":/workspace -w /workspace \
  -v "$HOME/.cache/huggingface":/root/.cache/huggingface \
  nvcr.io/nvidia/pytorch:26.12-py3 bash
# Inside container:
# pip install --no-cache-dir transformers datasets peft trl accelerate bitsandbytes
```

## NVIDIA NeMo Framework

Use `nvcr.io/nvidia/nemo:26.12` for speech, multimodal, and large-model pretraining/post-training pipelines:

```bash {"name":"nemo-interactive-shell","tag":"pytorch","excludeFromRunAll":"true","interactive":"true"}
podman run --rm -it --device nvidia.com/gpu=all \
  --ipc=host \
  -v "$PWD":/workspace -w /workspace \
  nvcr.io/nvidia/nemo:26.12 bash
```

## Further Reading

- [NVIDIA PyTorch Container Release Notes](https://docs.nvidia.com/deeplearning/frameworks/pytorch-release-notes/index.html)
- [NVIDIA NeMo Framework User Guide](https://docs.nvidia.com/nemo-framework/user-guide/latest/overview.html)
