---
title: Bare-Metal CUDA & GPUs
section: Overview & Platform
description: "CUDA 13.5.1 compilation, GPU selection, and GDS libcufile configuration on the host."
order: 4
runme:
  version: v3
skipPrompts: true
---

# Bare-Metal CUDA & GPUs

`nvidia-dgx` exposes CUDA 13.5.1, cuDNN 9.29.0, NCCL 2.32.7, and DCGM 4.8.0 under `/usr`. `/usr/lib/environment.d/60-cuda.conf` and `/etc/profile.d/cuda.sh` export `CUDA_HOME`, `CUDA_PATH`, `CUDAToolkit_ROOT`, `PATH`, and `PKG_CONFIG_PATH`.

```bash {"name":"cuda-nvcc-version","tag":"sysext-smoke,cuda","interactive":"false"}
nvcc --version
echo "CUDA_HOME=${CUDA_HOME:-/usr/lib/cuda}"
pkg-config --list-all | grep -E 'cudart|cublas|nccl' || true
```

Compile and run a minimal CUDA kernel:

```bash {"name":"cuda-baremetal-compile-smoke","tag":"gpu-smoke,cuda","interactive":"false"}
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/hello.cu" <<'EOF'
#include <cstdio>
#include <cuda_runtime.h>

__global__ void ping(int *out) { *out = 42; }

int main() {
  int *d_out = nullptr, h_out = 0;
  cudaError_t err = cudaMalloc(&d_out, sizeof(int));
  if (err != cudaSuccess) { fprintf(stderr, "cudaMalloc: %s\n", cudaGetErrorString(err)); return 1; }
  ping<<<1, 1>>>(d_out);
  err = cudaDeviceSynchronize();
  if (err != cudaSuccess) { fprintf(stderr, "sync: %s\n", cudaGetErrorString(err)); return 1; }
  cudaMemcpy(&h_out, d_out, sizeof(int), cudaMemcpyDeviceToHost);
  cudaFree(d_out);
  printf("CUDA kernel returned: %d\n", h_out);
  return h_out == 42 ? 0 : 1;
}
EOF
nvcc -O2 "$tmp/hello.cu" -o "$tmp/hello"
"$tmp/hello"
```

For `libnpp`, `libnvjpeg`, `cuda-gdb`, or Nsight tools, see [CUDA Kernels, Debugging & Nsight](workloads/07-cuda-kernels-nsight.md).

## GPU Selection & MIG

Use `CUDA_VISIBLE_DEVICES=<UUID>` (or `""` for CPU-only) to target devices:

```bash {"name":"cuda-list-gpus","tag":"gpu-smoke,cuda","interactive":"false"}
nvidia-smi --list-gpus
```

For declarative MIG partitioning (`nvidia-mig-parted`), see [DCGM, Observability & MIG](workloads/09-dcgm-observability-mig.md).

## GPUDirect Storage (`libcufile`)

`libcufile.so.0` and `libcufile_rdma.so.1` (`1.20.1.14`) are shipped with `/etc/cufile.json` seeded for `use_pci_p2pdma: true` and `allow_compat_mode: true`. Set both `use_pci_p2pdma` entries to `false` to force compatibility mode on an NVMe controller.
