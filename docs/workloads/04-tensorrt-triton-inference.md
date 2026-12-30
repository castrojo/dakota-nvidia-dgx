---
title: TensorRT & Triton Inference
section: Hero Workloads
description: Optimize models for low-latency FP16/FP8/NVFP4 inference with TensorRT and TensorRT-LLM, and serve them with Triton Inference Server.
order: 14
runme:
  version: v3
skipPrompts: true
---

# TensorRT & Triton Inference

Use **TensorRT** and **TensorRT-LLM** to compile models into hardware-specific inference engines (FP16, FP8, INT8, NVFP4), then serve them over HTTP/gRPC with **Triton Inference Server**.

## Verify Container Manifests (CI)

```bash {"name":"tensorrt-ci-manifests","tag":"ci,tensorrt","interactive":"false"}
for img in \
  nvcr.io/nvidia/tensorrt:26.12-py3 \
  nvcr.io/nvidia/tensorrt-llm/release:1.3.0 \
  nvcr.io/nvidia/tritonserver:26.12-py3; do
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

## Launch TensorRT-LLM Development Shell

```bash {"name":"tensorrt-llm-shell","tag":"tensorrt","excludeFromRunAll":"true","interactive":"true"}
podman run --rm -it --device nvidia.com/gpu=all \
  --ipc=host \
  -v "$PWD":/workspace -w /workspace \
  -v "$HOME/.cache/huggingface":/root/.cache/huggingface \
  nvcr.io/nvidia/tensorrt-llm/release:1.3.0 bash
```

## Serve a Model Repository with Triton

Place your model repository in `./model_repository` and start Triton with HTTP (`8000`), gRPC (`8001`), and Prometheus metrics (`8002`):

```bash {"name":"triton-serve-models","tag":"tensorrt","excludeFromRunAll":"true","interactive":"false"}
mkdir -p ./model_repository
podman run --rm -it --device nvidia.com/gpu=all \
  --ipc=host \
  -p 8000:8000 -p 8001:8001 -p 8002:8002 \
  -v "$PWD/model_repository":/models \
  nvcr.io/nvidia/tritonserver:26.12-py3 \
  tritonserver --model-repository=/models
```

## Further Reading

- [NVIDIA TensorRT Developer Guide](https://docs.nvidia.com/deeplearning/tensorrt/latest/index.html)
- [NVIDIA TensorRT-LLM Documentation](https://nvidia.github.io/TensorRT-LLM/)
- [NVIDIA Triton Inference Server Documentation](https://docs.nvidia.com/deeplearning/triton-inference-server/user-guide/docs/index.html)
