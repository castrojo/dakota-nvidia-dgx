---
title: Workload Catalog
section: Hero Workloads
description: Single-GPU Hero Workloads covering NVIDIA's entire software portfolio on Project Bluefin, each backed by executable Runme tests.
order: 10
runme:
  version: v3
skipPrompts: true
---

# Hero Workload Catalog

Every major pillar of NVIDIA's workstation and DGX software portfolio has its own dedicated, **Runme-testable** page tuned for a **single-GPU Project Bluefin workstation** using rootless **Podman + CDI**, **Podman Quadlets**, and **Homebrew**.

## Portfolio Matrix

| Workload Page | NVIDIA Portfolio Pillar | Primary Tools / Verified Container Images | Typical VRAM Tier | Runme Tag |
| --- | --- | --- | --- | --- |
| [Local AI & Coding Agents](01-local-ai-llmman.md) | Local LLM Runtime & UI | `llmman` (preinstalled), `ghcr.io/open-webui/open-webui:main` | 8–24+ GB | `llmman` |
| [LLM Serving (vLLM, SGLang & NIM)](02-llm-serving-vllm-nim.md) | Production Inference Serving | `nvcr.io/nvidia/vllm:26.12-py3`, `docker.io/lmsysorg/sglang:latest`, NVIDIA NIM | 16–96+ GB | `vllm` |
| [PyTorch, Fine-Tuning & NeMo](03-pytorch-finetuning-nemo.md) | Deep Learning & Post-Training | `nvcr.io/nvidia/pytorch:26.12-py3`, `nvcr.io/nvidia/nemo:26.12` | 12–96+ GB | `pytorch` |
| [TensorRT & Triton Inference](04-tensorrt-triton-inference.md) | Engine Optimization & Serving | `nvcr.io/nvidia/tensorrt:26.12-py3`, `nvcr.io/nvidia/tensorrt-llm/release:1.3.0`, `nvcr.io/nvidia/tritonserver:26.12-py3` | 8–48+ GB | `tensorrt` |
| [Generative Media & Multimodal](05-generative-media-multimodal.md) | Image, Audio & Vision AI | Diffusers/FLUX, ComfyUI, Whisper, Live VLM (`nvcr.io/nvidia/pytorch:26.12-py3`) | 8–24+ GB | `multimodal` |
| [RAPIDS, JAX & HPC SDK](06-rapids-hpc-scientific.md) | Data Science & Scientific Compute | `nvcr.io/nvidia/rapidsai/notebooks:26.12-cuda13`, `nvcr.io/nvidia/jax:26.12-py3`, `nvcr.io/nvidia/nvhpc:26.11-devel-cuda_multi-ubuntu24.04` | 8–48+ GB | `rapids` |
| [CUDA Kernels, Debugging & Nsight](07-cuda-kernels-nsight.md) | Core CUDA Platform & Profiling | Host `nvcc` 13.5.1, `nvcr.io/nvidia/cuda:13.5.1-devel-ubuntu26.04`, `cuda-gdb`, `compute-sanitizer`, `nsys`/`ncu` | Any CUDA GPU | `cuda` |
| [Physical AI, Robotics & BioNeMo](08-physical-ai-domain-sdks.md) | Domain Simulation & Science | `nvcr.io/nvidia/isaac-sim:5.1.0`, GR00T, `nvcr.io/nvidia/clara/bionemo-framework:2.7` | 16–96+ GB | `domain-sdks` |
| [DCGM, Observability & MIG](09-dcgm-observability-mig.md) | Telemetry, Health & Partitioning | `nvidia-dgx-status`, `dcgmi`, `dcgm-exporter.container`, `nvtop`, `nvidia-mig-parted` | Any CUDA GPU | `dcgm` |

## Choosing a Workload by VRAM

| VRAM Available | Recommended Starting Point |
| --- | --- |
| **8–12 GB** | `llmman` with quantized 7B–8B models, Whisper, CUDA kernel development, RAPIDS medium tables, TensorRT FP16/FP8 optimization |
| **16–24 GB** | 14B–32B quantized LLMs in `llmman` / vLLM, LoRA/QLoRA fine-tuning in PyTorch, FLUX/ComfyUI image generation, Isaac Sim headless |
| **32–96+ GB** | 70B+ quantized or 32B FP16 models in vLLM/SGLang/NIM, full NeMo workflows, Triton multi-model serving, BioNeMo & large simulation scenes |

## How Executable Runbooks Work

Every workload page (`01`–`09`) contains:

- A **`ci`** cell (runs in GitHub Actions with no GPU) verifying upstream container manifests via `skopeo inspect --raw` and Podman Quadlet syntax.
- A fast **`gpu-smoke`** cell (<60s) verifying real GPU execution on a Project Bluefin NVIDIA workstation.
- Ready-to-run interactive and production cells marked `excludeFromRunAll="true"` so they never block automated test runs.

See [Testing with Runme](../10-testing-with-runme.md) for full CLI usage.
