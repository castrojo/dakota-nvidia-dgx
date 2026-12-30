---
title: TensorRT, Triton & Dynamo Inference
section: Hero Workloads
description: "Optimize models for low-latency FP16/FP8/NVFP4 inference with TensorRT, trtllm-serve, Triton Inference Server, and NVIDIA Dynamo prototyping."
order: 14
runme:
  version: v3
skipPrompts: true
---

# TensorRT, Triton & Dynamo Inference

Use **TensorRT** and **TensorRT-LLM** (`trtllm-serve`) to run hardware-specific inference engines (FP16, FP8, INT8, NVFP4), **Triton Inference Server** for computer-vision/ONNX/multi-model pipelines, and **NVIDIA Dynamo** to prototype distributed serving graphs locally.

## Verify Container Manifests (CI)

```bash {"name":"tensorrt-ci-manifests","tag":"ci,tensorrt","interactive":"false"}
for img in \
  nvcr.io/nvidia/tensorrt:26.12-py3 \
  nvcr.io/nvidia/tensorrt-llm/release:1.3.0 \
  nvcr.io/nvidia/tritonserver:26.12-py3 \
  nvcr.io/nvidia/ai-dynamo/vllm-runtime:1.8.0; do
  skopeo inspect --raw "docker://${img}" >/dev/null
  echo "OK: ${img}"
done
```

## Single-GPU Smoke Test (`trtexec` & `tritonserver`)

```bash {"name":"tensorrt-gpu-smoke","tag":"gpu-smoke,tensorrt","interactive":"false"}
podman run --rm --device nvidia.com/gpu=all \
  nvcr.io/nvidia/tensorrt:26.12-py3 \
  bash -c 'nvidia-smi --list-gpus && python3 -c "import tensorrt as trt; print(\"TensorRT\", trt.__version__)"'

podman run --rm --device nvidia.com/gpu=all \
  nvcr.io/nvidia/tritonserver:26.12-py3 \
  bash -c 'nvidia-smi --list-gpus && tritonserver --help | head -n 5'
```

## Compile an ONNX Model with `trtexec`

```bash {"name":"tensorrt-build-engine","tag":"tensorrt","excludeFromRunAll":"true","interactive":"false"}
podman run --rm --device nvidia.com/gpu=all \
  -v "$PWD":/workspace -w /workspace \
  nvcr.io/nvidia/tensorrt:26.12-py3 \
  trtexec --onnx=model.onnx --saveEngine=model.plan --fp16
```

## Serve LLMs with `trtllm-serve`

`trtllm-serve` exposes an OpenAI-compatible server directly from TensorRT-LLM's PyTorch or compiled-engine backends:

```bash {"name":"tensorrt-llm-serve","tag":"tensorrt","excludeFromRunAll":"true","interactive":"false"}
mkdir -p "$HOME/.cache/huggingface"
podman run --rm --device nvidia.com/gpu=all \
  --ipc=host \
  -p 8000:8000 \
  -v "$HOME/.cache/huggingface":/root/.cache/huggingface \
  nvcr.io/nvidia/tensorrt-llm/release:1.3.0 \
  trtllm-serve Qwen/Qwen3-8B \
    --host 0.0.0.0 --port 8000 \
    --backend pytorch
```

> **Tip**
>
> On Ada/Hopper/Blackwell GPUs, swap in FP8 or **NVFP4** pre-quantized checkpoints for substantially lower VRAM usage and higher decode throughput.

## Serve a Model Repository with Triton

Triton Inference Server shines for **computer vision, ONNX/TensorRT ensembles, and multi-model pipelines**. Place your model repository in `./model_repository` and start Triton with HTTP (`8000`), gRPC (`8001`), and Prometheus metrics (`8002`):

```bash {"name":"triton-serve-models","tag":"tensorrt","excludeFromRunAll":"true","interactive":"false"}
mkdir -p ./model_repository
podman run --rm --device nvidia.com/gpu=all \
  --ipc=host \
  -p 8000:8000 -p 8001:8001 -p 8002:8002 \
  -v "$PWD/model_repository":/models \
  nvcr.io/nvidia/tritonserver:26.12-py3 \
  tritonserver --model-repository=/models
```

## NVIDIA Dynamo (Distributed Serving Prototyping)

> **Info**
>
> **NVIDIA Dynamo** is engineered for multi-node, disaggregated prefill/decode clusters and KV-cache-aware routing across vLLM, SGLang, and TensorRT-LLM. On a single-GPU workstation, use it mainly to prototype Dynamo configs and routing pipelines before deploying to a cluster.

```bash {"name":"dynamo-local-prototype","tag":"tensorrt","excludeFromRunAll":"true","interactive":"true"}
podman run --rm -it --device nvidia.com/gpu=all \
  --network=host --ipc=host \
  nvcr.io/nvidia/ai-dynamo/vllm-runtime:1.8.0 bash
# Inside container (single-GPU file-discovery prototype):
# python3 -m dynamo.frontend --http-port 8000 --discovery-backend file >/dev/null 2>&1 &
# python3 -m dynamo.vllm --model Qwen/Qwen3-0.6B --discovery-backend file
```

## Further Reading

- [NVIDIA TensorRT Developer Guide](https://docs.nvidia.com/deeplearning/tensorrt/latest/index.html)
- [NVIDIA TensorRT-LLM Documentation](https://nvidia.github.io/TensorRT-LLM/)
- [NVIDIA Triton Inference Server Documentation](https://docs.nvidia.com/deeplearning/triton-inference-server/user-guide/docs/index.html)
- [NVIDIA Dynamo Repository](https://github.com/ai-dynamo/dynamo)
