---
title: Bare-Metal CUDA & GPUs
section: Overview & Platform
description: Compiling with CUDA 13.5.1, selecting GPUs and MIG devices on bare metal, DCGM diagnostics, nvtop, and GPUDirect Storage basics.
order: 4
runme:
  version: v3
skipPrompts: true
---

# Bare-Metal CUDA & GPUs

For workloads that benefit from compiling or running directly against the host stack, the `nvidia-dgx` sysext exposes CUDA 13.5.1, cuDNN 9.29.0, NCCL 2.32.7, and DCGM 4.8.0 under `/usr`.

## CUDA Environment

The sysext installs `/usr/lib/environment.d/60-cuda.conf` for graphical sessions and seeds `/etc/profile.d/cuda.sh` for SSH and TTY login shells, exporting:

```ini
CUDA_HOME=/usr/lib/cuda
CUDA_PATH=/usr/lib/cuda
CUDAToolkit_ROOT=/usr/lib/cuda
PATH=/usr/lib/cuda/bin:${PATH}
PKG_CONFIG_PATH=/usr/lib/cuda/pkg-config:${PKG_CONFIG_PATH}
```

Verify the toolchain and libraries:

```bash {"name":"cuda-nvcc-version","tag":"sysext-smoke,cuda","interactive":"false"}
nvcc --version
echo "CUDA_HOME=${CUDA_HOME:-/usr/lib/cuda}"
pkg-config --list-all | grep -E 'cudart|cublas|nccl' || true
```

Compile and run a minimal CUDA kernel on bare metal:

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

If you need `libnpp`, `libnvjpeg`, `cuda-gdb`, or Nsight tools that are kept out of the sysext, use the official CUDA `devel` container with rootless Podman and CDI — see [CUDA Kernels, Debugging & Nsight](workloads/07-cuda-kernels-nsight.md).

## Selecting GPUs on Bare Metal

Use `nvidia-smi --list-gpus` to inspect your GPU UUID, or set `CUDA_VISIBLE_DEVICES` to target a specific device UUID (set `CUDA_VISIBLE_DEVICES=""` to force CPU-only execution):

```bash {"name":"cuda-list-gpus","tag":"gpu-smoke,cuda","interactive":"false"}
nvidia-smi --list-gpus
```

## Multi-Instance GPU (MIG)

On MIG-capable NVIDIA GPUs, the sysext ships `nvidia-mig-parted` (`v0.15.2`) and default profiles at `/usr/share/nvidia-mig-manager/config-default.yaml`:

```bash {"name":"cuda-mig-export","tag":"cuda","excludeFromRunAll":"true","interactive":"false"}
nvidia-mig-parted export
```

To apply a declarative MIG configuration and refresh CDI afterward:

```bash {"name":"cuda-mig-apply","tag":"cuda","excludeFromRunAll":"true","interactive":"false"}
sudo nvidia-mig-parted apply -f /usr/share/nvidia-mig-manager/config-default.yaml -c all-balanced
sudo systemctl start nvidia-cdi-refresh.service
nvidia-ctk cdi list
```

See [DCGM, Observability & MIG](workloads/09-dcgm-observability-mig.md) for full telemetry and diagnostic runbooks.

## GPUDirect Storage (GDS) Notes

The sysext ships `libcufile.so.0` and `libcufile_rdma.so.1` (`1.20.1.14`) and seeds `/etc/cufile.json` with PCI P2PDMA enabled (matching the host kernel's `CONFIG_PCI_P2PDMA=y`) and compatibility-mode fallback:

```json
{
  "properties": {
    "allow_compat_mode": true,
    "use_pci_p2pdma": true
  },
  "block": {
    "nvme": {
      "use_pci_p2pdma": true
    }
  }
}
```

Set both `use_pci_p2pdma` entries to `false` if you need to force compatibility mode on a specific NVMe controller.

> **Note**
>
> Traditional `nvidia-fs` GDS on RAID arrays requires the out-of-tree `nvidia-fs` kernel module and `gds-tools` (`gdscheck.py`), which are not bundled in this workstation sysext. See the upstream [GPUDirect Storage documentation](https://docs.nvidia.com/gpudirect-storage/) for server deployments.

## Upstream NVIDIA Documentation

- [CUDA Programming Guide](https://docs.nvidia.com/cuda/cuda-programming-guide/)
- [NVIDIA Multi-Instance GPU (MIG) User Guide](https://docs.nvidia.com/datacenter/tesla/mig-user-guide/index.html)
- [NVIDIA DCGM User Guide](https://docs.nvidia.com/datacenter/dcgm/latest/user-guide/index.html)
