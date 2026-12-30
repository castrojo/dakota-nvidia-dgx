---
title: Containers & Podman
section: Overview & Platform
description: Running rootless GPU containers, NGC images, offline image transfers, and persistent Podman Quadlets with CDI on Project Bluefin.
order: 3
runme:
  version: v3
skipPrompts: true
---

# Containers & Podman

Project Bluefin runs GPU containers with **rootless Podman** and the **Container Device Interface (CDI)**. Because Podman runs without a privileged background daemon, you do not need `sudo` or elevated group membership to launch GPU workloads.

## How CDI GPU Passthrough Works

The `nvidia-dgx` sysext enables `nvidia-cdi-refresh.path` and `nvidia-cdi-refresh.service`, which automatically generate `/var/run/cdi/nvidia.yaml` whenever the host driver or toolkit updates.

Inspect the detected CDI device names:

```bash {"name":"podman-cdi-check","tag":"sysext-smoke,podman","interactive":"false"}
nvidia-ctk cdi list
```

If you need to regenerate the CDI specification manually (for example after changing MIG partitions):

```bash {"name":"podman-cdi-refresh","tag":"podman","excludeFromRunAll":"true","interactive":"false"}
sudo systemctl start nvidia-cdi-refresh.service
nvidia-ctk cdi list
```

## Selecting GPUs with Podman

Pass GPUs to containers with `--device nvidia.com/gpu=<selector>`:

| Target | Podman CDI Flag |
| --- | --- |
| All GPUs (recommended on single-GPU workstations) | `--device nvidia.com/gpu=all` |
| By index | `--device nvidia.com/gpu=0` |
| By GPU UUID | `--device nvidia.com/gpu=GPU-<UUID>` |
| By MIG slice UUID | `--device nvidia.com/gpu=MIG-<UUID>` |

### Expose Your GPU

```bash {"name":"podman-gpu-smoke","tag":"gpu-smoke,podman","interactive":"false"}
podman run --rm --device nvidia.com/gpu=all \
  nvcr.io/nvidia/cuda:13.5.1-base-ubuntu26.04 nvidia-smi --list-gpus
```

### Verify Base & Devel CUDA Images (No GPU Required)

```bash {"name":"podman-verify-cuda-images","tag":"ci,podman","interactive":"false"}
for img in \
  nvcr.io/nvidia/cuda:13.5.1-base-ubuntu26.04 \
  nvcr.io/nvidia/cuda:13.5.1-devel-ubuntu26.04; do
  skopeo inspect --raw "docker://${img}" >/dev/null
  echo "OK: ${img}"
done
```

### Expose by Specific UUID or MIG Slice

```bash {"name":"podman-pin-uuid","tag":"podman","excludeFromRunAll":"true","interactive":"false"}
# Replace with a UUID from `nvidia-smi --list-gpus`
GPU_UUID="GPU-dc598de6-dd4d-2f43-549f-f7b4847865a5"
podman run --rm --device "nvidia.com/gpu=${GPU_UUID}" \
  nvcr.io/nvidia/cuda:13.5.1-base-ubuntu26.04 nvidia-smi --list-gpus
```

> **Tip**
>
> Container images can use any Linux userspace base. What matters is driver-to-CUDA compatibility: the CUDA version shown at the top right of `nvidia-smi` is the maximum CUDA runtime version the host driver supports without forward-compatibility libraries.

## Working with NVIDIA NGC Containers

1. Verify TLS reachability to `nvcr.io` (a `401 Unauthorized` response confirms connectivity):

```bash {"name":"podman-ngc-reachability","tag":"ci,podman","interactive":"false"}
code="$(curl -sS -o /dev/null -w '%{http_code}' https://nvcr.io/v2/)"
echo "nvcr.io status: ${code}"
test "$code" = "401" -o "$code" = "200"
```

2. Authenticate with your NGC API key (username is literally `$oauthtoken`):

```bash {"name":"podman-ngc-login","tag":"podman","excludeFromRunAll":"true","interactive":"true"}
podman login nvcr.io
```

3. Pull and launch an NGC container:

```bash {"name":"podman-pytorch-shell","tag":"podman","excludeFromRunAll":"true","interactive":"true"}
podman pull nvcr.io/nvidia/pytorch:26.12-py3
podman run --rm -it --device nvidia.com/gpu=all \
  --ipc=host \
  -v "$PWD":/workspace \
  nvcr.io/nvidia/pytorch:26.12-py3
```

> **Note**
>
> Include `--ipc=host` for PyTorch multi-process data loaders.

## Saving & Loading Container Images (Offline Transfer)

For air-gapped or bandwidth-constrained workstations, move images as tarballs using rootless Podman or `skopeo` (preinstalled on Project Bluefin):

```bash {"name":"podman-offline-archive","tag":"podman","excludeFromRunAll":"true","interactive":"false"}
# Copy directly without pulling into local storage:
skopeo copy docker://nvcr.io/nvidia/pytorch:26.12-py3 docker-archive:pytorch-26.12-py3.tar

# On the target workstation:
podman load -i pytorch-26.12-py3.tar
podman images
```

## Persistent GPU Services with Podman Quadlets

Define long-running inference servers, notebooks, or telemetry exporters as **Podman Quadlets** under `~/.config/containers/systemd/`, managed natively by `systemd --user`.

Copy the shipped DCGM exporter Quadlet template into your user config directory:

```bash {"name":"podman-install-dcgm-quadlet","tag":"podman","excludeFromRunAll":"true","interactive":"false"}
mkdir -p ~/.config/containers/systemd
cp /usr/share/nvidia-dgx/quadlets/dcgm-exporter.container ~/.config/containers/systemd/
systemctl --user daemon-reload
systemctl --user enable --now dcgm-exporter.service
systemctl --user status dcgm-exporter.service
```

Check metrics locally with `curl -s http://127.0.0.1:9400/metrics | head`.

> **Info**
>
> If you want a user Quadlet service to stay running after you log out, enable linger once: `loginctl enable-linger "$USER"`.

## Further Reading

- Browse runnable single-GPU **Hero Workloads** in [Workload Catalog](workloads/00-workload-catalog.md).
- [NVIDIA Container Toolkit — CDI Support](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/cdi-support.html)
- [NVIDIA NGC Catalog User Guide](https://docs.nvidia.com/ngc/latest/ngc-catalog-user-guide.html)
- [NVIDIA PyTorch Container Release Notes](https://docs.nvidia.com/deeplearning/frameworks/pytorch-release-notes/index.html)
