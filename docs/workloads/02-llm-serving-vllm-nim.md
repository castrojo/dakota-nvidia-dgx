---
title: LLM Serving (vLLM, SGLang & NIM)
section: Hero Workloads
description: "High-throughput single-GPU OpenAI-compatible LLM and agent serving with vLLM, SGLang (RadixAttention), FP8/NVFP4 quantization, and NVIDIA NIM via rootless Podman Quadlets."
order: 12
runme:
  version: v3
skipPrompts: true
---

# LLM Serving (`vLLM`, `SGLang` & `NVIDIA NIM`)

For continuous batching, PagedAttention, FP8 KV caches, tool-calling and reasoning parsers, and long-context OpenAI-compatible APIs (32K–128K+), run **vLLM**, **SGLang**, or **NVIDIA NIM** in rootless **Podman + CDI**.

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
PublishPort=127.0.0.1:8000:8000
Volume=%h/.cache/huggingface:/root/.cache/huggingface
Exec=vllm serve Qwen/Qwen3-8B --host 0.0.0.0 --port 8000 --gpu-memory-utilization 0.80 --max-model-len 32768 --kv-cache-dtype fp8 --enable-auto-tool-choice --tool-call-parser hermes --reasoning-parser qwen3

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

Modern coding and agent harnesses depend on structured tool calling (`--enable-auto-tool-choice --tool-call-parser`), separated thinking traces (`--reasoning-parser`), and long contexts backed by FP8 KV cache compression:

```bash {"name":"vllm-serve-local","tag":"vllm","excludeFromRunAll":"true","interactive":"false"}
mkdir -p ~/.cache/huggingface
podman run --rm --device nvidia.com/gpu=all \
  --ipc=host \
  -p 8000:8000 \
  -v "$HOME/.cache/huggingface":/root/.cache/huggingface \
  nvcr.io/nvidia/vllm:26.12-py3 \
  vllm serve Qwen/Qwen3-8B \
    --host 0.0.0.0 --port 8000 \
    --gpu-memory-utilization 0.80 \
    --max-model-len 32768 \
    --kv-cache-dtype fp8 \
    --enable-auto-tool-choice \
    --tool-call-parser hermes \
    --reasoning-parser qwen3
```

> **Tip**
>
> **Desktop / UMA safety & quantization:** On Wayland workstations or unified-memory systems (such as DGX Spark), keep `--gpu-memory-utilization` around `0.75–0.80` to avoid desktop compositor hitching or aggressive UMA swapping. For larger MoE and reasoning models (such as Qwen3-Coder, Nemotron-3, or DeepSeek-V4 Flash checkpoints), use `--quantization fp8` on Ada/Hopper/Blackwell GPUs or pre-quantized **NVFP4** checkpoints on Blackwell GPUs (`RTX 5090`, `RTX PRO 6000 Blackwell`, `GB10`).

## Launch SGLang Server (Prefix Caching for Multi-Turn Agents)

Pick **vLLM** for the broadest out-of-the-box model and quantization catalog. Pick **SGLang** when running multi-turn coding agents or structured generation loops where **RadixAttention** prefix caching drastically reduces time-to-first-token (TTFT) across shared conversation history:

```bash {"name":"sglang-serve-local","tag":"vllm","excludeFromRunAll":"true","interactive":"false"}
mkdir -p ~/.cache/huggingface
podman run --rm --device nvidia.com/gpu=all \
  --ipc=host \
  -p 30000:30000 \
  -v "$HOME/.cache/huggingface":/root/.cache/huggingface \
  docker.io/lmsysorg/sglang:latest \
  python3 -m sglang.launch_server \
    --model-path Qwen/Qwen3-8B \
    --host 0.0.0.0 --port 30000 \
    --mem-fraction-static 0.80 \
    --context-length 32768 \
    --tool-call-parser qwen25 \
    --reasoning-parser qwen3
```

## NVIDIA NIM Microservices

NVIDIA NIM containers (`nvcr.io/nim/...`) package tuned inference engines behind standardized OpenAI-compatible APIs. Authenticate once with `podman login nvcr.io` and export your `NGC_API_KEY` (because NIM images require NGC authentication, they are excluded from unauthenticated CI manifest checks). Browse current NIM images — including the Nemotron-3 family — at [build.nvidia.com](https://build.nvidia.com/):

```bash {"name":"nim-serve-example","tag":"vllm","excludeFromRunAll":"true","interactive":"false"}
: "${NGC_API_KEY:?Set NGC_API_KEY from https://build.nvidia.com/}"
mkdir -p ~/.cache/nim
podman run --rm --device nvidia.com/gpu=all \
  --ipc=host \
  -e NGC_API_KEY \
  -p 8000:8000 \
  -v "$HOME/.cache/nim":/opt/nim/.cache \
  nvcr.io/nim/nvidia/llama-3.1-nemotron-nano-8b-v1:latest
```

## Further Reading

- [vLLM Documentation](https://docs.vllm.ai/)
- [SGLang Documentation](https://docs.sglang.ai/)
- [NVIDIA NIM for LLMs](https://docs.nvidia.com/nim/large-language-models/latest/introduction.html)
