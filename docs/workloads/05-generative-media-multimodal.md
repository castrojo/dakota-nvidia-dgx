---
title: Generative Media & Multimodal
section: Hero Workloads
description: Single-GPU image generation (Diffusers, FLUX, ComfyUI), Whisper speech-to-text, and vision-language models in rootless Podman.
order: 15
runme:
  version: v3
skipPrompts: true
---

# Generative Media & Multimodal

Run modern image, audio, and vision-language workloads locally on a single GPU inside rootless **Podman + CDI** using NVIDIA's tuned PyTorch and vLLM containers.

## Verify Container Manifests (CI)

```bash {"name":"multimodal-ci-manifests","tag":"ci,multimodal","interactive":"false"}
for img in \
  nvcr.io/nvidia/pytorch:26.12-py3 \
  nvcr.io/nvidia/vllm:26.12-py3; do
  skopeo inspect --raw "docker://${img}" >/dev/null
  echo "OK: ${img}"
done
```

## Single-GPU Smoke Test (CUDA SDPA Attention)

Verifies scaled dot-product attention (the core primitive used by diffusion, audio, and VLM transformers) runs cleanly on your GPU:

```bash {"name":"multimodal-gpu-smoke","tag":"gpu-smoke,multimodal","interactive":"false"}
podman run --rm --device nvidia.com/gpu=all --ipc=host \
  nvcr.io/nvidia/pytorch:26.12-py3 \
  python3 - <<'EOF'
import torch, torch.nn.functional as F
assert torch.cuda.is_available()
q = torch.randn(1, 8, 256, 64, device="cuda", dtype=torch.float16)
k = torch.randn_like(q)
v = torch.randn_like(q)
out = F.scaled_dot_product_attention(q, k, v)
torch.cuda.synchronize()
print("CUDA SDPA multimodal smoke OK:", tuple(out.shape))
EOF
```

## Image Generation (Diffusers / FLUX)

Launch a PyTorch workspace with Hugging Face cache persistence:

```bash {"name":"multimodal-diffusers-shell","tag":"multimodal","excludeFromRunAll":"true","interactive":"true"}
mkdir -p "$HOME/.cache/huggingface"
podman run --rm -it --device nvidia.com/gpu=all \
  --ipc=host \
  -v "$PWD":/workspace -w /workspace \
  -v "$HOME/.cache/huggingface":/root/.cache/huggingface \
  nvcr.io/nvidia/pytorch:26.12-py3 bash
# Inside container:
# pip install --no-cache-dir diffusers transformers accelerate safetensors sentencepiece
```

## ComfyUI Node-Based Workflow Server

Run ComfyUI isolated in rootless Podman with local model and output directories mounted:

```bash {"name":"multimodal-comfyui","tag":"multimodal","excludeFromRunAll":"true","interactive":"true"}
mkdir -p "$HOME/comfyui"
podman run --rm -it --device nvidia.com/gpu=all \
  --ipc=host \
  -p 8188:8188 \
  -v "$HOME/comfyui":/workspace -w /workspace \
  nvcr.io/nvidia/pytorch:26.12-py3 bash
# Inside container (first run):
# git clone https://github.com/comfyanonymous/ComfyUI.git .
# pip install --no-cache-dir -r requirements.txt
# python3 main.py --listen 0.0.0.0 --port 8188
```

## Whisper Speech-to-Text Transcription

```bash {"name":"multimodal-whisper-shell","tag":"multimodal","excludeFromRunAll":"true","interactive":"true"}
mkdir -p "$HOME/.cache/huggingface"
podman run --rm -it --device nvidia.com/gpu=all \
  --ipc=host \
  -v "$PWD":/workspace -w /workspace \
  -v "$HOME/.cache/huggingface":/root/.cache/huggingface \
  nvcr.io/nvidia/pytorch:26.12-py3 bash
# Inside container:
# pip install --no-cache-dir faster-whisper
```

## Live Vision-Language Models (VLM)

Serve vision-capable LLMs with vLLM (for example `Qwen/Qwen2.5-VL-7B-Instruct`) using the same OpenAI-compatible server pattern documented in [LLM Serving](02-llm-serving-vllm-nim.md):

```bash {"name":"multimodal-vlm-serve","tag":"multimodal","excludeFromRunAll":"true","interactive":"false"}
mkdir -p "$HOME/.cache/huggingface"
podman run --rm -it --device nvidia.com/gpu=all \
  --ipc=host \
  -p 8000:8000 \
  -v "$HOME/.cache/huggingface":/root/.cache/huggingface \
  nvcr.io/nvidia/vllm:26.12-py3 \
  vllm serve Qwen/Qwen2.5-VL-7B-Instruct \
    --host 0.0.0.0 --port 8000 \
    --gpu-memory-utilization 0.85 \
    --max-model-len 8192
```

## Further Reading

- [Hugging Face Diffusers Documentation](https://huggingface.co/docs/diffusers/)
- [ComfyUI Repository](https://github.com/comfyanonymous/ComfyUI)
- [NVIDIA DGX Playbooks](https://github.com/NVIDIA/dgx-spark-playbooks)
