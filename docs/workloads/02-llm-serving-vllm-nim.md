---
title: LLM Serving (vLLM, SGLang & NIM)
section: Hero Workloads
description: High-throughput single-GPU OpenAI-compatible LLM and VLM serving with vLLM, SGLang, and NVIDIA NIM via rootless Podman Quadlets.
order: 12
runme:
  version: v3
skipPrompts: true
---

# LLM Serving (`vLLM`, `SGLang` & `NVIDIA NIM`)

For continuous batching, PagedAttention, FP8 KV caches, and production OpenAI-compatible APIs on a single GPU, run **vLLM**, **SGLang**, or **NVIDIA NIM** in rootless **Podman + CDI**.

## Verify Container Manifests & Quadlet Syntax (CI)

```bash {"name":"vllm-ci-manifests","tag":"ci,vllm","interactive":"false"}
for img in \
  nvcr.io/nvidia/vllm:26.12-py3 \
  docker.io/lmsysorg/sglang:latest; do
  skopeo inspect --raw "docker://${img}" >/dev/null
  echo "OK: ${img}"
done
```

Validate the single-GPU vLLM Quadlet unit:

```bash {"name":"vllm-quadlet-dryrun","tag":"ci,vllm","interactive":"false"}
if [ ! -x /usr/libexec/podman/quadlet ]; then
  echo "quadlet binary not present; skipping dryrun"
  exit 0
fi
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/vllm.container" <<'EOF'
[Unit]
Description=vLLM Single-GPU OpenAI-Compatible Server
After=network-online.target

[Container]
Image=nvcr.io/nvidia/vllm:26.12-py3
AddDevice=nvidia.com/gpu=all
PodmanArgs=--ipc=host
PublishPort=8000:8000
Volume=%h/.cache/huggingface:/root/.cache/huggingface
Exec=vllm serve Qwen/Qwen2.5-7B-Instruct --host 0.0.0.0 --port 8000 --gpu-memory-utilization 0.85 --max-model-len 8192

[Service]
Restart=on-failure

[Install]
WantedBy=default.target
EOF
XDG_CONFIG_HOME="$tmp" QUADLET_UNIT_DIRS="$tmp" /usr/libexec/podman/quadlet --user --dryrun >/dev/null
echo "vLLM Quadlet dry-run OK"
```

## Single-GPU Smoke Test

Verify vLLM imports cleanly and sees your GPU inside the NGC container without downloading model weights:

```bash {"name":"vllm-gpu-smoke","tag":"gpu-smoke,vllm","interactive":"false"}
podman run --rm --device nvidia.com/gpu=all --ipc=host \
  nvcr.io/nvidia/vllm:26.12-py3 \
  python3 -c "import torch, vllm; assert torch.cuda.is_available(); print('vLLM', vllm.__version__, 'GPU:', torch.cuda.get_device_name(0))"
```

## Launch vLLM Server

Tune `--gpu-memory-utilization` and `--max-model-len` to fit your workstation's VRAM alongside desktop compositors:

```bash {"name":"vllm-serve-local","tag":"vllm","excludeFromRunAll":"true","interactive":"false"}
mkdir -p ~/.cache/huggingface
podman run --rm -it --device nvidia.com/gpu=all \
  --ipc=host \
  -p 8000:8000 \
  -v "$HOME/.cache/huggingface":/root/.cache/huggingface \
  nvcr.io/nvidia/vllm:26.12-py3 \
  vllm serve Qwen/Qwen2.5-7B-Instruct \
    --host 0.0.0.0 --port 8000 \
    --gpu-memory-utilization 0.85 \
    --max-model-len 8192
```

## Launch SGLang Server

```bash {"name":"sglang-serve-local","tag":"vllm","excludeFromRunAll":"true","interactive":"false"}
mkdir -p ~/.cache/huggingface
podman run --rm -it --device nvidia.com/gpu=all \
  --ipc=host \
  -p 30000:30000 \
  -v "$HOME/.cache/huggingface":/root/.cache/huggingface \
  docker.io/lmsysorg/sglang:latest \
  python3 -m sglang.launch_server \
    --model-path Qwen/Qwen2.5-7B-Instruct \
    --host 0.0.0.0 --port 30000
```

## NVIDIA NIM Microservices

NVIDIA NIM containers (`nvcr.io/nim/...`) package optimized inference engines with standardized OpenAI-compatible APIs. Authenticate once with `podman login nvcr.io` and export your `NGC_API_KEY` (because NIM images require NGC authentication, they are excluded from unauthenticated CI manifest checks):

```bash {"name":"nim-serve-example","tag":"vllm","excludeFromRunAll":"true","interactive":"false"}
: "${NGC_API_KEY:?Set NGC_API_KEY from https://build.nvidia.com/}"
mkdir -p ~/.cache/nim
podman run --rm -it --device nvidia.com/gpu=all \
  --ipc=host \
  -e NGC_API_KEY \
  -p 8000:8000 \
  -v "$HOME/.cache/nim":/opt/nim/.cache \
  nvcr.io/nim/meta/llama-3.1-8b-instruct:latest
```

## Further Reading

- [vLLM Documentation](https://docs.vllm.ai/)
- [SGLang Documentation](https://docs.sglang.ai/)
- [NVIDIA NIM for LLMs](https://docs.nvidia.com/nim/large-language-models/latest/introduction.html)
