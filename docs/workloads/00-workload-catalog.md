---
title: Workload Catalog
section: Hero Workloads
description: "Single-GPU Hero Workloads covering NVIDIA's workstation AI, media, agents, RAG, and CUDA portfolio on Project Bluefin, each backed by executable Runme tests."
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
| [Local AI & Coding Agents](01-local-ai-llmman.md) | Local LLM Runtime & Agent CLI | `llmman` (preinstalled, port `17434`, `llmman launch`), `ghcr.io/open-webui/open-webui:main` | 8–32+ GB | `llmman` |
| [Autonomous Agents & Private RAG](10-autonomous-agents-rag.md) | Sandboxed Agents & Doc RAG | `OpenShell` / `NemoClaw`, `quay.io/docling-project/docling-serve-cu128:latest`, `docker.io/qdrant/qdrant:latest` | 8–32+ GB | `agents-rag` |
| [LLM Serving (vLLM, SGLang & NIM)](02-llm-serving-vllm-nim.md) | High-Throughput Agent Serving | `nvcr.io/nvidia/vllm:26.12-py3`, `docker.io/lmsysorg/sglang:latest` (FP8/NVFP4, tool/reasoning parsers), NVIDIA NIM | 16–96+ GB | `vllm` |
| [PyTorch, Unsloth, GRPO & NeMo](03-pytorch-finetuning-nemo.md) | Fine-Tuning, RLVR & Training | `docker.io/unsloth/unsloth:latest` (Unsloth Studio + GRPO), `nvcr.io/nvidia/pytorch:26.12-py3`, `nvcr.io/nvidia/nemo:26.12` | 12–96+ GB | `pytorch` |
| [TensorRT, Triton & Dynamo Inference](04-tensorrt-triton-inference.md) | Engine Optimization & Serving | `nvcr.io/nvidia/tensorrt:26.12-py3`, `nvcr.io/nvidia/tensorrt-llm/release:1.3.0` (`trtllm-serve`), `nvcr.io/nvidia/tritonserver:26.12-py3`, `nvcr.io/nvidia/ai-dynamo/vllm-runtime:1.8.0` | 8–48+ GB | `tensorrt` |
| [Generative Media & Multimodal](05-generative-media-multimodal.md) | Video, Image, Voice AI & VLMs | ComfyUI Quadlet (**LTX-2.x**, **Wan 2.2**, FLUX), `faster-whisper` / Nemotron ASR, `ghcr.io/remsky/kokoro-fastapi-gpu:latest`, Chatterbox TTS, Qwen3-VL | 16–96+ GB | `multimodal` |
| [RAPIDS, JAX & HPC SDK](06-rapids-hpc-scientific.md) | Data Science & Scientific Compute | `nvcr.io/nvidia/rapidsai/notebooks:26.12-cuda13` (`cudf.pandas`), `nvcr.io/nvidia/jax:26.12-py3`, `nvcr.io/nvidia/nvhpc:26.11-devel-cuda_multi-ubuntu24.04` | 8–48+ GB | `rapids` |
| [CUDA Kernels, Debugging & Nsight](07-cuda-kernels-nsight.md) | CUDA C++, Triton & Profiling | Host `nvcc` 13.5.1, `compute-sanitizer`, `@triton.jit` (PyTorch), `nvcr.io/nvidia/cuda:13.5.1-devel-ubuntu26.04`, `cuda-gdb`, `nsys`/`ncu` | Any CUDA GPU | `cuda` |
| [Physical AI, Robotics & BioNeMo](08-physical-ai-domain-sdks.md) | Simulation, World Models & Science | `nvcr.io/nvidia/isaac-sim:6.0.0`, `nvcr.io/nvidia/isaac-lab:3.1.0`, `nvcr.io/nvidia/cosmos/cosmos-curator:2.0.1`, GR00T, `nvcr.io/nvidia/clara/bionemo-framework:2.7` | 16–96+ GB | `domain-sdks` |
| [DCGM, Observability & MIG](09-dcgm-observability-mig.md) | Telemetry, Power Limits & MIG | `nvidia-dgx-status`, `dcgmi`, `dcgm-exporter.container`, `nvtop`, `nvidia-smi -pl`, `nvidia-mig-parted` | Any CUDA GPU | `dcgm` |

## Choosing a Workload by VRAM

| VRAM / Hardware Tier | Recommended Starting Point |
| --- | --- |
| **8–16 GB** | `llmman launch` with quantized 7B–14B models, OpenShell + Docling/Qdrant RAG, Kokoro TTS & `faster-whisper`, Triton/CUDA kernels, `cudf.pandas` |
| **24–32 GB (e.g. RTX 4090 / 5090)** | 27B–35B MoE/dense coding models in `llmman` / vLLM / SGLang (FP8/NVFP4), Unsloth Studio LoRA/QLoRA/GRPO, ComfyUI with FLUX & **LTX-2.x / Wan 2.2**, Qwen3-VL, Isaac Sim headless |
| **48–96+ GB (e.g. RTX PRO 6000 Blackwell / DGX Spark 128 GB UMA)** | Large MoE & reasoning models (`Nemotron-3`, `DeepSeek-V4 Flash`, 70B+ FP8/NVFP4) with 32K–128K agent contexts, full **Wan 2.2 / LTX-2.x** pipelines, Isaac Lab RL training, Cosmos curation, BioNeMo |

Run any workload cell with [Runme](../10-testing-with-runme.md) (`ci`, `sysext-smoke`, `gpu-smoke`, or per-workload tag).
