---
title: Containers & Podman
section: Overview & Platform
description: "Rootless GPU containers, NGC images, offline transfers, and Podman Quadlets with CDI."
order: 3
runme:
  version: v3
skipPrompts: true
---

# Containers & Podman

Project Bluefin runs GPU containers with rootless **Podman** and **CDI**. `nvidia-cdi-refresh.service` maintains `/var/run/cdi/nvidia.yaml` automatically.

```bash {"name":"podman-cdi-check","tag":"sysext-smoke,podman","interactive":"false"}
nvidia-ctk cdi list
```

Regenerate manually (for example after changing MIG partitions):

```bash {"name":"podman-cdi-refresh","tag":"podman","excludeFromRunAll":"true","interactive":"false"}
sudo systemctl start nvidia-cdi-refresh.service
nvidia-ctk cdi list
```

## GPU Selectors

| Target | Flag |
| --- | --- |
| All GPUs | `--device nvidia.com/gpu=all` |
| By index | `--device nvidia.com/gpu=0` |
| By UUID | `--device nvidia.com/gpu=GPU-<UUID>` |
| By MIG slice | `--device nvidia.com/gpu=MIG-<UUID>` |

```bash {"name":"podman-gpu-smoke","tag":"gpu-smoke,podman","interactive":"false"}
podman run --rm --device nvidia.com/gpu=all \
  nvcr.io/nvidia/cuda:13.5.1-base-ubuntu26.04 nvidia-smi --list-gpus
```

```bash {"name":"podman-verify-cuda-images","tag":"ci,podman","interactive":"false"}
for img in \
  nvcr.io/nvidia/cuda:13.5.1-base-ubuntu26.04 \
  nvcr.io/nvidia/cuda:13.5.1-devel-ubuntu26.04; do
  skopeo inspect --raw "docker://${img}" >/dev/null
  echo "OK: ${img}"
done
```

```bash {"name":"podman-pin-uuid","tag":"podman","excludeFromRunAll":"true","interactive":"false"}
GPU_UUID="GPU-dc598de6-dd4d-2f43-549f-f7b4847865a5"
podman run --rm --device "nvidia.com/gpu=${GPU_UUID}" \
  nvcr.io/nvidia/cuda:13.5.1-base-ubuntu26.04 nvidia-smi --list-gpus
```

## NVIDIA NGC Containers

Check registry reachability (`401` confirms TLS connectivity), then log in with username `$oauthtoken`:

```bash {"name":"podman-ngc-reachability","tag":"ci,podman","interactive":"false"}
code="$(curl -sS -o /dev/null -w '%{http_code}' https://nvcr.io/v2/)"
echo "nvcr.io status: ${code}"
test "$code" = "401" -o "$code" = "200"
```

```bash {"name":"podman-ngc-login","tag":"podman","excludeFromRunAll":"true","interactive":"true"}
podman login nvcr.io
```

```bash {"name":"podman-pytorch-shell","tag":"podman","excludeFromRunAll":"true","interactive":"true"}
podman pull nvcr.io/nvidia/pytorch:26.12-py3
podman run --rm -it --device nvidia.com/gpu=all \
  --ipc=host \
  -v "$PWD":/workspace \
  nvcr.io/nvidia/pytorch:26.12-py3
```

## Offline Image Transfer

```bash {"name":"podman-offline-archive","tag":"podman","excludeFromRunAll":"true","interactive":"false"}
skopeo copy docker://nvcr.io/nvidia/pytorch:26.12-py3 docker-archive:pytorch-26.12-py3.tar
podman load -i pytorch-26.12-py3.tar
podman images
```

## Podman Quadlets

Install the shipped Prometheus DCGM exporter template:

```bash {"name":"podman-install-dcgm-quadlet","tag":"podman","excludeFromRunAll":"true","interactive":"false"}
mkdir -p ~/.config/containers/systemd
cp /usr/share/nvidia-dgx/quadlets/dcgm-exporter.container ~/.config/containers/systemd/
systemctl --user daemon-reload
systemctl --user enable --now dcgm-exporter.service
systemctl --user status dcgm-exporter.service
```

To keep user Quadlets running after logout: `sudo loginctl enable-linger "$USER"`.

## Further Reading

- [Workload Catalog](workloads/00-workload-catalog.md)
- [NVIDIA Container Toolkit — CDI Support](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/cdi-support.html)
