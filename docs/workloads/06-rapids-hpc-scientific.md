---
title: RAPIDS, JAX & HPC SDK
section: Hero Workloads
description: "GPU-accelerated data science with RAPIDS cuDF/cuML (including zero-code-change cudf.pandas), JAX numerical computing, and NVIDIA HPC SDK compilers on Project Bluefin."
order: 16
runme:
  version: v3
skipPrompts: true
---

# RAPIDS, JAX & HPC SDK

Move tabular ETL, graph analytics, machine learning, scientific array workloads, and OpenACC/CUDA Fortran builds onto your GPU with NVIDIA's CUDA-X containers.

## Verify Container Manifests (CI)

```bash {"name":"rapids-ci-manifests","tag":"ci,rapids","interactive":"false"}
for img in \
  nvcr.io/nvidia/rapidsai/notebooks:26.12-cuda13 \
  nvcr.io/nvidia/jax:26.12-py3 \
  nvcr.io/nvidia/nvhpc:26.11-devel-cuda_multi-ubuntu24.04; do
  skopeo inspect --raw "docker://${img}" >/dev/null
  echo "OK: ${img}"
done
```

## Single-GPU Smoke Test (`cuDF` & `JAX`)

```bash {"name":"rapids-gpu-smoke","tag":"gpu-smoke,rapids","interactive":"false"}
podman run --rm --device nvidia.com/gpu=all --ipc=host \
  --entrypoint python3 \
  nvcr.io/nvidia/rapidsai/notebooks:26.12-cuda13 \
  -c "import cudf; from cuml.cluster import KMeans; df=cudf.DataFrame({'x':[0.0,1.0,10.0,11.0],'y':[0.0,1.0,10.0,11.0]}); km=KMeans(n_clusters=2,n_init='auto').fit(df); print('cuDF+cuML KMeans OK:', km.labels_.to_arrow().to_pylist())"

podman run --rm --device nvidia.com/gpu=all --ipc=host \
  nvcr.io/nvidia/jax:26.12-py3 \
  python3 -c "import jax; devs=jax.devices(); print('JAX devices:', devs); assert any(d.platform=='gpu' for d in devs)"
```

## Zero-Code-Change `pandas` & `scikit-learn` Acceleration

Run existing `pandas` scripts on your GPU without rewriting a line of code using `python3 -m cudf.pandas` (and `python3 -m cuml.accel` for `scikit-learn` estimators):

```bash {"name":"rapids-cudf-pandas-demo","tag":"rapids","excludeFromRunAll":"true","interactive":"false"}
podman run --rm --device nvidia.com/gpu=all --ipc=host \
  --entrypoint python3 \
  nvcr.io/nvidia/rapidsai/notebooks:26.12-cuda13 \
  -m cudf.pandas -c "import pandas as pd, numpy as np; df=pd.DataFrame({'k': np.random.randint(0, 100, 1_000_000), 'v': np.random.rand(1_000_000)}); print(df.groupby('k')['v'].mean().head())"
```

## Launch RAPIDS JupyterLab Notebooks

The `rapidsai/notebooks` image starts JupyterLab automatically as its entrypoint:

```bash {"name":"rapids-jupyterlab","tag":"rapids","excludeFromRunAll":"true","interactive":"false"}
podman run --rm --device nvidia.com/gpu=all \
  --ipc=host \
  -p 127.0.0.1:8888:8888 \
  -v "$PWD":/home/rapids/notebooks/workspace \
  nvcr.io/nvidia/rapidsai/notebooks:26.12-cuda13
```

## NVIDIA HPC SDK (`nvc++`, `nvfortran`, OpenACC)

Compile GPU-accelerated C++ standard parallelism (`-stdpar=gpu`), OpenACC, or CUDA Fortran in rootless Podman:

```bash {"name":"nvhpc-shell","tag":"rapids","excludeFromRunAll":"true","interactive":"true"}
podman run --rm -it --device nvidia.com/gpu=all \
  -v "$PWD":/workspace -w /workspace \
  nvcr.io/nvidia/nvhpc:26.11-devel-cuda_multi-ubuntu24.04 bash
# Inside container:
# nvc++ -stdpar=gpu -O3 my_parallel_app.cpp -o my_parallel_app
# nvfortran -acc -O3 my_openacc_app.f90 -o my_openacc_app
```

## Further Reading

- [NVIDIA RAPIDS Documentation](https://docs.rapids.ai/)
- [NVIDIA JAX Toolbox](https://github.com/NVIDIA/JAX-Toolbox)
- [NVIDIA HPC SDK Documentation](https://docs.nvidia.com/hpc-sdk/index.html)
