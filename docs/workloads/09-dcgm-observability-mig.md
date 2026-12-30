---
title: DCGM, Observability & MIG
section: Hero Workloads
description: Monitor GPU health, run DCGM diagnostics, deploy the rootless dcgm-exporter Podman Quadlet, and partition MIG-capable GPUs.
order: 19
runme:
  version: v3
skipPrompts: true
---

# DCGM, Observability & MIG

Monitor GPU thermals, memory errors, clocks, and health continuously using **DCGM 4.8.0**, **`nvidia-dgx-status`**, **`nvtop`**, and **`nvidia-mig-parted`**.

## Verify Exporter Manifest & Quadlet Syntax (CI)

```bash {"name":"dcgm-ci-check","tag":"ci,dcgm","interactive":"false"}
skopeo inspect --raw docker://nvcr.io/nvidia/k8s/dcgm-exporter:latest >/dev/null
echo "OK: nvcr.io/nvidia/k8s/dcgm-exporter:latest"

if [ -x /usr/libexec/podman/quadlet ]; then
  qsrc=""
  for candidate in \
    "${REPO_ROOT:-}/files/nvidia-dgx/dcgm-exporter.container" \
    "files/nvidia-dgx/dcgm-exporter.container" \
    "../files/nvidia-dgx/dcgm-exporter.container" \
    "../../files/nvidia-dgx/dcgm-exporter.container" \
    "/usr/share/nvidia-dgx/quadlets/dcgm-exporter.container"; do
    if [ -n "$candidate" ] && [ -f "$candidate" ]; then
      qsrc="$candidate"
      break
    fi
  done
  test -n "$qsrc" || { echo "ERROR: dcgm-exporter.container not found" >&2; exit 1; }
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  cp "$qsrc" "$tmp/dcgm-exporter.container"
  XDG_CONFIG_HOME="$tmp" QUADLET_UNIT_DIRS="$tmp" /usr/libexec/podman/quadlet --user --dryrun >/dev/null
  echo "dcgm-exporter.container Quadlet dry-run OK ($qsrc)"
fi
```

## Verify Telemetry & MIG Tools

```bash {"name":"dcgm-sysext-smoke","tag":"sysext-smoke,dcgm","interactive":"false"}
for cmd in dcgmi nv-hostengine nvtop nvidia-mig-parted nvidia-dgx-status; do
  command -v "$cmd" >/dev/null || { echo "MISSING: $cmd" >&2; exit 1; }
done
nvtop --version
nvidia-mig-parted --version
```

## Single-GPU Smoke Test (`nvidia-dgx-status` & DCGM Level-1 Diag)

```bash {"name":"dcgm-gpu-smoke","tag":"gpu-smoke,dcgm","interactive":"false"}
nvidia-dgx-status
dcgmi discovery -l
dcgmi diag -r 1
```

## Live Monitoring (`dcgmi dmon` & `nvtop`)

```bash {"name":"dcgm-live-monitor","tag":"dcgm","excludeFromRunAll":"true","interactive":"true"}
# Interactive GPU telemetry table: power, clocks, SM/mem utilization, temps, XIDs
dcgmi dmon -e 150,155,203,204,1001,1002
```

Launch `nvtop` for a full-screen interactive GPU process monitor:

```bash {"name":"dcgm-nvtop","tag":"dcgm","excludeFromRunAll":"true","interactive":"true"}
nvtop
```

## Deploy Prometheus `dcgm-exporter` as a User Quadlet

```bash {"name":"dcgm-install-exporter","tag":"dcgm","excludeFromRunAll":"true","interactive":"false"}
mkdir -p ~/.config/containers/systemd
cp /usr/share/nvidia-dgx/quadlets/dcgm-exporter.container ~/.config/containers/systemd/
systemctl --user daemon-reload
systemctl --user enable --now dcgm-exporter.service
curl -sS http://127.0.0.1:9400/metrics | head -n 20
```

## Declarative MIG Partitioning (`nvidia-mig-parted`)

```bash {"name":"dcgm-mig-export","tag":"dcgm","excludeFromRunAll":"true","interactive":"false"}
nvidia-mig-parted export
```

## Further Reading

- [NVIDIA DCGM User Guide](https://docs.nvidia.com/datacenter/dcgm/latest/user-guide/index.html)
- [NVIDIA DCGM Exporter](https://github.com/NVIDIA/dcgm-exporter)
- [NVIDIA MIG Partition Editor](https://github.com/NVIDIA/mig-parted)
