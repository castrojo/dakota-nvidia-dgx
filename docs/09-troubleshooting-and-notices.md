---
title: Troubleshooting & Notices
section: Operations & Reference
description: "Diagnostics for CDI, DCGM, TuneD, OpenShell, Homebrew preinstall, and dm-verity, plus licenses."
order: 33
runme:
  version: v3
skipPrompts: true
---

# Troubleshooting & Notices

### `nvcc` / `CUDA_HOME` Missing in Shell

Run `source /etc/profile.d/cuda.sh` (or `./scripts/session-integrate.sh install` to refresh live session env), and confirm `systemd-sysext status`.

### `podman run --device nvidia.com/gpu=all` Fails

```bash {"name":"troubleshoot-device-nodes","tag":"gpu-smoke,troubleshoot","interactive":"false"}
nvidia-smi --query-gpu=name,driver_version --format=csv,noheader
ls -l /dev/nvidiactl /dev/nvidia0
```

```bash {"name":"troubleshoot-cdi-refresh","tag":"troubleshoot","excludeFromRunAll":"true","interactive":"false"}
systemctl status nvidia-cdi-refresh.service nvidia-cdi-refresh.path --no-pager
sudo systemctl start nvidia-cdi-refresh.service
nvidia-ctk cdi list
```

### `llmman` / `runme` Missing

```bash {"name":"troubleshoot-brew-preinstall","tag":"troubleshoot","excludeFromRunAll":"true","interactive":"false"}
systemctl --user start brew-preinstall.service
journalctl --user -u brew-preinstall.service -n 40 --no-pager
```

### `tuned-ppd` Conflicts with `power-profiles-daemon`

```bash {"name":"troubleshoot-tuned-conflict","tag":"troubleshoot","excludeFromRunAll":"true","interactive":"false"}
systemctl status power-profiles-daemon tuned tuned-ppd --no-pager || true
sudo systemctl stop power-profiles-daemon.service
sudo systemctl restart tuned.service tuned-ppd.service
tuned-adm active
```

### `nvidia-dcgm` / `nvidia-persistenced` Fails

```bash {"name":"troubleshoot-dcgm-service","tag":"troubleshoot","excludeFromRunAll":"true","interactive":"false"}
sudo systemd-sysusers
sudo systemd-tmpfiles --create /usr/lib/tmpfiles.d/nvidia-dgx.conf
journalctl -u nvidia-dcgm.service -u nvidia-persistenced.service -n 50 --no-pager
```

### `openshell-gateway.service` Fails

```bash {"name":"troubleshoot-openshell-gateway","tag":"troubleshoot","excludeFromRunAll":"true","interactive":"false"}
systemctl --user status podman.socket openshell-gateway.service --no-pager || true
grep -E "^$(id -un):" /etc/subuid /etc/subgid || true
openshell-gateway config preflight || true
journalctl --user -u openshell-gateway.service -n 50 --no-pager
```

- **Multi-user port `17670` collision:** disable on secondary accounts (`systemctl --user disable --now openshell-gateway.service`) or set a unique `bind_address` in `~/.config/openshell/gateway.toml`.
- **Keep running after logout:** `sudo loginctl enable-linger "$USER"`.

### Signature Verification Fails

```bash {"name":"troubleshoot-verity-keys","tag":"troubleshoot","excludeFromRunAll":"true","interactive":"false"}
openssl x509 -in /etc/verity.d/nvidia-dgx-sysext-verity.crt -noout -subject -dates
gpg --show-keys /etc/systemd/import-pubring.pgp 2>/dev/null || gpg --show-keys /etc/systemd/import-pubring.gpg
```

## Licenses & Notices

Component licenses live at `/usr/share/licenses/nvidia-dgx/` and `/usr/share/licenses/openshell/`.

- **CNCF:** OpenShell, Container Device Interface (CDI), Prometheus, and OpenTelemetry are hosted by the [Cloud Native Computing Foundation](https://www.cncf.io/).
- **NVIDIA:** Independent Project Bluefin documentation; not affiliated with or endorsed by NVIDIA Corporation. See the [NVIDIA DGX OS 8 User Guide](https://docs.nvidia.com/baseos/dgx-os-8-user-guide/) for upstream docs.
