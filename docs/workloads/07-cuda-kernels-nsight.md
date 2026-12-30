---
title: CUDA Kernels, Debugging & Nsight
section: Hero Workloads
description: "Compile custom CUDA C++ and Python Triton kernels on bare metal or in containers with cuda-gdb, compute-sanitizer, and Nsight profilers."
order: 17
runme:
  version: v3
skipPrompts: true
---

# CUDA Kernels, Debugging & Nsight

The sysext ships CUDA 13.5.1 (`nvcc`, `compute-sanitizer`, cuDNN, cuBLAS, NCCL) on the host. For `cuda-gdb`, `libnpp`, `libnvjpeg`, or Nsight tools, launch the official `nvcr.io/nvidia/cuda:13.5.1-devel-ubuntu26.04` container with rootless **Podman + CDI**.

## Verify Container Manifest (CI)

```bash {"name":"cuda-devel-ci-manifest","tag":"ci,cuda","interactive":"false"}
skopeo inspect --raw docker://nvcr.io/nvidia/cuda:13.5.1-devel-ubuntu26.04 >/dev/null
echo "OK: nvcr.io/nvidia/cuda:13.5.1-devel-ubuntu26.04"
```

## Verify Host CUDA Toolchain

```bash {"name":"cuda-toolkit-sysext-smoke","tag":"sysext-smoke,cuda","interactive":"false"}
nvcc --version
command -v compute-sanitizer >/dev/null
compute-sanitizer --version
```

## Single-GPU Smoke Test (SAXPY Kernel + `compute-sanitizer`)

```bash {"name":"cuda-saxpy-gpu-smoke","tag":"gpu-smoke,cuda","interactive":"false"}
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/saxpy.cu" <<'EOF'
#include <cmath>
#include <cstdio>
#include <vector>
#include <cuda_runtime.h>

__global__ void saxpy(int n, float a, const float *x, float *y) {
  int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i < n) y[i] = a * x[i] + y[i];
}

int main() {
  const int n = 1 << 16;
  std::vector<float> hx(n, 1.0f), hy(n, 2.0f);
  float *dx = nullptr, *dy = nullptr;
  cudaMalloc(&dx, n * sizeof(float));
  cudaMalloc(&dy, n * sizeof(float));
  cudaMemcpy(dx, hx.data(), n * sizeof(float), cudaMemcpyHostToDevice);
  cudaMemcpy(dy, hy.data(), n * sizeof(float), cudaMemcpyHostToDevice);
  saxpy<<<(n + 255) / 256, 256>>>(n, 2.0f, dx, dy);
  cudaDeviceSynchronize();
  cudaMemcpy(hy.data(), dy, n * sizeof(float), cudaMemcpyDeviceToHost);
  cudaFree(dx);
  cudaFree(dy);
  float max_err = 0.0f;
  for (int i = 0; i < n; ++i) max_err = std::fmax(max_err, std::fabs(hy[i] - 4.0f));
  printf("SAXPY max error: %f\n", max_err);
  return max_err < 1e-5f ? 0 : 1;
}
EOF
nvcc -O2 -lineinfo "$tmp/saxpy.cu" -o "$tmp/saxpy"
compute-sanitizer "$tmp/saxpy"
```

## Python GPU Kernels (`@triton.jit` & CUTLASS/CuTe)

Most AI kernel engineers iterate in Python with **OpenAI Triton** (`@triton.jit`) or **CUTLASS / CuTe DSL** alongside `torch.compile` and PyTorch Profiler before dropping down to raw CUDA C++. Run a fused Triton vector-add kernel inside `nvcr.io/nvidia/pytorch:26.12-py3`:

```bash {"name":"cuda-triton-kernel","tag":"cuda","excludeFromRunAll":"true","interactive":"false"}
podman run --rm -i --device nvidia.com/gpu=all --ipc=host \
  nvcr.io/nvidia/pytorch:26.12-py3 \
  bash -euo pipefail -c 'cat > /tmp/triton_add.py && python3 /tmp/triton_add.py' <<'EOF'
import torch, triton, triton.language as tl

@triton.jit
def add_kernel(x_ptr, y_ptr, out_ptr, n_elements, BLOCK: tl.constexpr):
    pid = tl.program_id(0)
    offs = pid * BLOCK + tl.arange(0, BLOCK)
    mask = offs < n_elements
    tl.store(out_ptr + offs, tl.load(x_ptr + offs, mask=mask) + tl.load(y_ptr + offs, mask=mask), mask=mask)

n = 1 << 20
x = torch.rand(n, device="cuda", dtype=torch.float16)
y = torch.rand(n, device="cuda", dtype=torch.float16)
out = torch.empty_like(x)
add_kernel[(triton.cdiv(n, 1024),)](x, y, out, n, BLOCK=1024)
max_err = (out - (x + y)).abs().max().item()
print(f"Triton {triton.__version__} vector add OK (max_err={max_err})")
EOF
```

## Debug with `cuda-gdb` in Podman

Add `--cap-add=SYS_PTRACE` so `cuda-gdb` can attach cleanly inside the container:

```bash {"name":"cuda-gdb-container-shell","tag":"cuda","excludeFromRunAll":"true","interactive":"true"}
podman run --rm -it \
  --device nvidia.com/gpu=all \
  --cap-add=SYS_PTRACE \
  -v "$PWD":/workspace -w /workspace \
  nvcr.io/nvidia/cuda:13.5.1-devel-ubuntu26.04 bash
# Inside container:
# nvcc -G -g my_kernel.cu -o my_kernel
# cuda-gdb ./my_kernel
```

## Profiling with Nsight Systems (`nsys`) & Nsight Compute (`ncu`)

Grant `PERFMON` capability when collecting hardware performance counters in containers (use `--cap-add=SYS_ADMIN` only if a specific Nsight Compute metric requires unrestricted kernel profiling counters). Note that `nsys` is also bundled in many NGC PyTorch containers for profiling `torch.compile` and Triton workloads:

```bash {"name":"cuda-nsight-profile","tag":"cuda","excludeFromRunAll":"true","interactive":"false"}
# Example: capture a timeline report inside a CUDA devel container
podman run --rm \
  --device nvidia.com/gpu=all \
  --cap-add=PERFMON \
  -v "$PWD":/workspace -w /workspace \
  nvcr.io/nvidia/cuda:13.5.1-devel-ubuntu26.04 \
  bash -c "command -v nsys >/dev/null && nsys profile -o report ./my_app || echo 'Install nsight-systems in container'"
```

## Further Reading

- [CUDA C++ Programming Guide](https://docs.nvidia.com/cuda/cuda-c-programming-guide/)
- [OpenAI Triton Tutorials](https://triton-lang.org/main/getting-started/tutorials/)
- [NVIDIA CUDA-GDB Guide](https://docs.nvidia.com/cuda/cuda-gdb/)
- [NVIDIA Compute Sanitizer](https://docs.nvidia.com/compute-sanitizer/)
- [NVIDIA Nsight Systems User Guide](https://docs.nvidia.com/nsight-systems/)
