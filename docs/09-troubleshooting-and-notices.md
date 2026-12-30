---
title: Troubleshooting & Notices
section: Operations & Reference
description: Diagnostic runbooks for common sysext, CDI, DCGM, Homebrew, and TuneD issues, plus licenses and independent attribution notices.
order: 33
runme:
  version: v3
skipPrompts: true
---

# Troubleshooting & Notices

## Common Issues & Fixes

### `nvcc` or `CUDA_HOME` Is Missing in a Shell

`/usr/lib/environment.d/60-cuda.conf` configures graphical sessions and `/etc/profile.d/cuda.sh` configures login shells. `just install` also pushes these variables into your live session automatically.

- In an already-open terminal, run `source /etc/profile.d/cuda.sh` (or open a new terminal tab).
- To re-apply live session variables, `brew-preinstall`, and the menu entry without logging out, run `./scripts/session-integrate.sh install`.
- Confirm the sysext is merged: `systemd-sysext status`.
- Verify `/usr/lib/cuda/bin/nvcc --version` works directly.

### `podman run --device nvidia.com/gpu=all` Fails

1. Verify the host kernel module and device nodes exist:

```bash {"name":"troubleshoot-device-nodes","tag":"gpu-smoke,troubleshoot","interactive":"false"}
nvidia-smi --query-gpu=name,driver_version --format=csv,noheader
ls -l /dev/nvidiactl /dev/nvidia0
```

2. Check the CDI refresh unit and regenerate the spec:

```bash {"name":"troubleshoot-cdi-refresh","tag":"troubleshoot","excludeFromRunAll":"true","interactive":"false"}
systemctl status nvidia-cdi-refresh.service nvidia-cdi-refresh.path --no-pager
sudo systemctl start nvidia-cdi-refresh.service
nvidia-ctk cdi list
```

3. Confirm `/var/run/cdi/nvidia.yaml` exists and is readable.

### `llmman` or `runme` Is Not Yet Installed

Trigger the Homebrew preinstall service manually in your user session and check its logs:

```bash {"name":"troubleshoot-brew-preinstall","tag":"troubleshoot","excludeFromRunAll":"true","interactive":"false"}
systemctl --user start brew-preinstall.service
journalctl --user -u brew-preinstall.service -n 40 --no-pager
```

### `tuned-ppd` Conflicts with `power-profiles-daemon`

TuneD and `power-profiles-daemon` both claim the `org.freedesktop.UPower.PowerProfiles` D-Bus name:

```bash {"name":"troubleshoot-tuned-conflict","tag":"troubleshoot","excludeFromRunAll":"true","interactive":"false"}
systemctl status power-profiles-daemon tuned tuned-ppd --no-pager || true
sudo systemctl stop power-profiles-daemon.service
sudo systemctl restart tuned.service tuned-ppd.service
tuned-adm active
```

### `nvidia-dcgm.service` or `nvidia-persistenced.service` Will Not Start

Check logs for missing sysusers or permissions:

```bash {"name":"troubleshoot-dcgm-service","tag":"troubleshoot","excludeFromRunAll":"true","interactive":"false"}
sudo systemd-sysusers
sudo systemd-tmpfiles --create /usr/lib/tmpfiles.d/nvidia-dgx.conf
journalctl -u nvidia-dcgm.service -u nvidia-persistenced.service -n 50 --no-pager
```

### Sysext Fails Signature Verification

Ensure the installed certificate and keyring match the release you are pulling:

```bash {"name":"troubleshoot-verity-keys","tag":"troubleshoot","excludeFromRunAll":"true","interactive":"false"}
openssl x509 -in /etc/verity.d/nvidia-dgx-sysext-verity.crt -noout -subject -dates
gpg --show-keys /etc/systemd/import-pubring.pgp 2>/dev/null || gpg --show-keys /etc/systemd/import-pubring.gpg
```

## Licenses

Full license texts for every component bundled inside this sysext are installed locally at:

```text
/usr/share/licenses/nvidia-dgx/
```

This includes licenses for CUDA Core, CUDA Math Libs, cuDNN, NCCL, NVIDIA Container Toolkit, `libnvidia-container`, DCGM, `lshw`, `nvtop`, `nvidia-mig-parted`, and TuneD.

## Notices & Attribution

This documentation is **independent Project Bluefin documentation** written for workstations using Podman, Flatpak, Homebrew, `systemd-sysext`, and Runme. It is not affiliated with, endorsed by, or a reproduction of NVIDIA's proprietary DGX OS User Guide.

- NVIDIA®, DGX™, CUDA®, cuDNN, NCCL, DCGM, TensorRT™, Triton™, RAPIDS™, NeMo™, Isaac™, BioNeMo™, ConnectX®, and BlueField® are trademarks or registered trademarks of NVIDIA Corporation.
- For official NVIDIA DGX documentation, release notes, EULAs, and product security advisories, visit the [NVIDIA DGX OS 8 User Guide](https://docs.nvidia.com/baseos/dgx-os-8-user-guide/) and [NVIDIA Product Security](https://www.nvidia.com/en-us/security/).
