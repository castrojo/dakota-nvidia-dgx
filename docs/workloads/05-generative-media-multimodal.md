---
title: Generative Media & Multimodal
section: Hero Workloads
description: "Single-GPU video generation (LTX-2.x, Wan 2.2), FLUX image workflows via a persistent ComfyUI Quadlet, local Voice AI (Whisper, Nemotron ASR, Kokoro/Chatterbox TTS), and VLMs in rootless Podman."
order: 15
runme:
  version: v3
skipPrompts: true
---

# Generative Media & Multimodal

Run modern video, image, speech, and vision-language workloads locally inside rootless **Podman + CDI** using NVIDIA's tuned PyTorch and vLLM containers alongside GPU-accelerated voice microservices.

## Verify Container Manifests & Quadlet Syntax (CI)

```bash {"name":"multimodal-ci-manifests","tag":"ci,multimodal","interactive":"false"}
for img in \
  nvcr.io/nvidia/pytorch:26.12-py3 \
  nvcr.io/nvidia/vllm:26.12-py3 \
  ghcr.io/remsky/kokoro-fastapi-gpu:latest; do
  skopeo inspect --raw "docker://${img}" >/dev/null
  echo "OK: ${img}"
done
```

Validate the persistent ComfyUI Podman Quadlet unit:

```bash {"name":"comfyui-quadlet-dryrun","tag":"ci,multimodal","interactive":"false"}
if [ ! -x /usr/libexec/podman/quadlet ]; then
  echo "quadlet binary not present; skipping dryrun"
  exit 0
fi
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/comfyui.container" <<'EOF'
[Unit]
Description=ComfyUI Image and Video Generation Server
After=network-online.target

[Container]
Image=nvcr.io/nvidia/pytorch:26.12-py3
AddDevice=nvidia.com/gpu=all
PodmanArgs=--ipc=host
PublishPort=127.0.0.1:8188:8188
Volume=%h/comfyui:/workspace
WorkingDir=/workspace
Exec=/workspace/.venv/bin/python3 main.py --listen 0.0.0.0 --port 8188

[Service]
Restart=on-failure

[Install]
WantedBy=default.target
EOF
XDG_CONFIG_HOME="$tmp" QUADLET_UNIT_DIRS="$tmp" /usr/libexec/podman/quadlet --user --dryrun >/dev/null
echo "ComfyUI Quadlet dry-run OK"
```

## Single-GPU Smoke Test (CUDA SDPA Attention)

Verifies scaled dot-product attention (the core primitive used by diffusion, audio, video, and VLM transformers) runs cleanly on your GPU:

```bash {"name":"multimodal-gpu-smoke","tag":"gpu-smoke,multimodal","interactive":"false"}
podman run --rm -i --device nvidia.com/gpu=all --ipc=host \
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

## ComfyUI: Image & Video Generation (FLUX, LTX-2.x, Wan 2.2)

**ComfyUI** is the standard node-based workstation hub for open-weight image and video generation:

| VRAM Tier | Recommended Local Workflows |
| --- | --- |
| **16–24 GB** | **FLUX** (FP8/NF4), compact/quantized **LTX-Video** & **Wan** with CPU offloading |
| **32–48 GB** | **LTX-2.3 / LTX-2.5** (NVFP8 synced audio-video), **Wan 2.2** image-to-video, fast FLUX LoRAs |
| **48–96+ GB** | Full FP8/FP16 **Wan 2.2** & **LTX-2.x** multi-shot pipelines with minimal offloading |

### 1. One-Time ComfyUI Workspace Setup

Clone ComfyUI into `$HOME/comfyui` and install dependencies into `$HOME/comfyui/.venv` so packages persist across container restarts:

```bash {"name":"multimodal-comfyui-setup","tag":"multimodal","excludeFromRunAll":"true","interactive":"false"}
mkdir -p "$HOME/comfyui"
if [ ! -d "$HOME/comfyui/.git" ]; then
  git clone https://github.com/comfyanonymous/ComfyUI.git "$HOME/comfyui"
fi
podman run --rm --device nvidia.com/gpu=all --ipc=host \
  -v "$HOME/comfyui":/workspace -w /workspace \
  nvcr.io/nvidia/pytorch:26.12-py3 \
  bash -c 'python3 -m venv --system-site-packages /workspace/.venv && /workspace/.venv/bin/pip install --no-cache-dir -r requirements.txt'
```

### 2. Deploy ComfyUI as a Persistent Podman Quadlet

```bash {"name":"multimodal-comfyui-quadlet","tag":"multimodal","excludeFromRunAll":"true","interactive":"false"}
mkdir -p "$HOME/comfyui" "$HOME/.config/containers/systemd"
cat > "$HOME/.config/containers/systemd/comfyui.container" <<'EOF'
[Unit]
Description=ComfyUI Image and Video Generation Server
After=network-online.target

[Container]
Image=nvcr.io/nvidia/pytorch:26.12-py3
AddDevice=nvidia.com/gpu=all
PodmanArgs=--ipc=host
PublishPort=127.0.0.1:8188:8188
Volume=%h/comfyui:/workspace
WorkingDir=/workspace
Exec=/workspace/.venv/bin/python3 main.py --listen 0.0.0.0 --port 8188

[Service]
Restart=on-failure

[Install]
WantedBy=default.target
EOF
systemctl --user daemon-reload
systemctl --user enable --now comfyui.service
echo "ComfyUI available at http://127.0.0.1:8188"
```

## Local Voice AI (STT + Expressive TTS)

### Speech-to-Text (`faster-whisper` & Nemotron ASR)

For batch transcription, run **faster-whisper** (CTranslate2 CUDA backend) in PyTorch. For live streaming dictation and multi-speaker diarization, look at **NVIDIA Nemotron ASR Streaming / Transcribe**:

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

### Expressive Text-to-Speech (`Kokoro` FastAPI GPU & `Chatterbox`)

Run **Kokoro** (lightweight Apache-2.0 open-weight TTS) as an OpenAI-compatible `/v1/audio/speech` server on port `8880`. For zero-shot voice cloning and expressive multi-character narration, pair it with **Chatterbox TTS** inside your PyTorch/ComfyUI workspace:

```bash {"name":"multimodal-kokoro-tts","tag":"multimodal","excludeFromRunAll":"true","interactive":"false"}
podman run --rm --device nvidia.com/gpu=all \
  -p 127.0.0.1:8880:8880 \
  ghcr.io/remsky/kokoro-fastapi-gpu:latest
# Test from another terminal:
# curl -sS http://127.0.0.1:8880/v1/audio/speech \
#   -H "Content-Type: application/json" \
#   -d '{"model":"kokoro","input":"Hello from Project Bluefin.","voice":"af_heart"}' \
#   -o hello.mp3
```

## Live Vision-Language Models (VLM)

Serve vision-capable LLMs (for example `Qwen/Qwen3-VL-8B-Instruct`) with vLLM using the same OpenAI-compatible server pattern documented in [LLM Serving](02-llm-serving-vllm-nim.md):

```bash {"name":"multimodal-vlm-serve","tag":"multimodal","excludeFromRunAll":"true","interactive":"false"}
mkdir -p "$HOME/.cache/huggingface"
podman run --rm -it --device nvidia.com/gpu=all \
  --ipc=host \
  -p 8000:8000 \
  -v "$HOME/.cache/huggingface":/root/.cache/huggingface \
  nvcr.io/nvidia/vllm:26.12-py3 \
  vllm serve Qwen/Qwen3-VL-8B-Instruct \
    --host 0.0.0.0 --port 8000 \
    --gpu-memory-utilization 0.80 \
    --max-model-len 16384
```

## Further Reading

- [ComfyUI Repository](https://github.com/comfyanonymous/ComfyUI)
- [Kokoro FastAPI Repository](https://github.com/remsky/Kokoro-FastAPI)
- [Hugging Face Diffusers Documentation](https://huggingface.co/docs/diffusers/)
- [NVIDIA DGX Playbooks](https://github.com/NVIDIA/dgx-spark-playbooks)
