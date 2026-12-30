# dakota-nvidia-dgx

Signed full-fat `systemd-sysext` (EROFS + `dm-verity` DDI) of the **NVIDIA DGX workstation stack** for [Project Bluefin Dakota](https://github.com/projectbluefin/dakota) (`x86-64`).

## Contents

| Component | Version | Purpose |
|---|---|---|
| CUDA Toolkit + Math Libs | `13.5.1` | `nvcc`, `ptxas`, `nvlink`, `compute-sanitizer`, `cuda-gdb`, `cudart`, `cuBLAS`, `cuFFT`, `cuRAND`, `cuSOLVER`, `cuSPARSE`, `cuFile`, `NPP`, `nvJPEG` |
| cuDNN | `9.29.0` | Deep neural network primitives (`libcudnn*.so.9`) |
| NCCL | `2.32.7` | Multi-GPU collective communications (`libnccl.so.2`) |
| Docker Engine | source-built | `docker`, `dockerd`, `containerd`, `runc`, Compose, Buildx |
| NVIDIA Container Toolkit | `v1.20.3` | `nvidia-ctk`, `nvidia-container-runtime`, `nvidia-container-cli`, `nvidia-cdi-hook` |
| DCGM | `4.8.0` | `dcgmi`, `nv-hostengine`, `libdcgm.so.4` |
| Utilities & Tuning | `4.0.0` / `2.29.0` | `nvtop`, `lshw`, `TuneD` (`tuned`, `tuned-adm`, `tuned-ppd`) |

The NVIDIA kernel driver stays on the host (`dakota-nvidia` / `dakota-nvidia-gaming`). Installing via `just install` turns the complete DGX workstation stack on out of the box (Docker socket, CDI auto-refresh, DCGM, persistenced, and TuneD `dakota-nvidia-workstation` via `tuned-ppd`), and `just uninstall` cleanly restores `power-profiles-daemon`.

## Quick Install

```bash
git clone https://github.com/castrojo/dakota-nvidia-dgx.git
cd dakota-nvidia-dgx
just install
```

`just install` handles everything automatically:
- Installs `nvidia-dgx-sysext-verity.crt` into `/etc/verity.d/` and idempotently appends the OpenPGP key to `/etc/systemd/import-pubring.pgp` (or `.gpg` on `sysext-test` hosts).
- Configures `systemd-sysupdate`, pulls and verifies the signed DDI, enables `systemd-sysext.service`, and merges with `--image-policy=root=signed`.
- Runs `systemd-sysusers`, `systemd-tmpfiles --create /usr/lib/tmpfiles.d/nvidia-dgx.conf` (seeding `/etc` config templates only if missing), `udevadm`, and `ldconfig`.
- Adds your user to the `docker` group, swaps `power-profiles-daemon` for `tuned-ppd`, enables and starts `docker.socket`, `nvidia-cdi-refresh.path`, `nvidia-dcgm.service`, `nvidia-persistenced.service`, `tuned.service`, and `tuned-ppd.service`, triggers `nvidia-cdi-refresh.service`, and adds a `systemd-sysext.service.d/50-nvidia-dgx.conf` drop-in so those units auto-start after every reboot.

Log out and back in once (or run `newgrp docker`) for non-sudo `docker` and CUDA environment variables.

To remove and restore `power-profiles-daemon`:

```bash
just uninstall
```

## Manual Install (Without Cloning)

```bash
RELEASE_URL="https://github.com/castrojo/dakota-nvidia-dgx/releases/latest/download"
sudo install -d /etc/verity.d /etc/sysupdate.nvidia-dgx.d /etc/systemd
curl -fsSL "$RELEASE_URL/nvidia-dgx-sysext-verity.crt" | sudo tee /etc/verity.d/nvidia-dgx-sysext-verity.crt >/dev/null
if [ -f /etc/systemd/import-pubring.gpg ] && [ ! -f /etc/systemd/import-pubring.pgp ]; then
  KEYRING=/etc/systemd/import-pubring.gpg
else
  KEYRING=/etc/systemd/import-pubring.pgp
fi
curl -fsSL "$RELEASE_URL/nvidia-dgx-sysext-gpg.pgp" | sudo tee -a "$KEYRING" >/dev/null
curl -fsSL "$RELEASE_URL/sysupdate.nvidia-dgx.component" | sudo tee /etc/sysupdate.nvidia-dgx.component >/dev/null
curl -fsSL "$RELEASE_URL/50-nvidia-dgx.transfer" | sudo tee /etc/sysupdate.nvidia-dgx.d/50-nvidia-dgx.transfer >/dev/null
sudo /usr/lib/systemd/systemd-sysupdate --component=nvidia-dgx update
sudo systemctl enable --now systemd-sysext.service
sudo systemd-sysext --image-policy=root=signed refresh
sudo systemd-sysusers
sudo systemd-tmpfiles --create /usr/lib/tmpfiles.d/nvidia-dgx.conf
sudo udevadm control --reload-rules && sudo udevadm trigger
sudo ldconfig
```

## Automatic Updates & Rollback

```bash
sudo systemctl enable --now systemd-sysupdate-update.timer
updatectl list
sudo updatectl update component:nvidia-dgx
```

`InstancesMax=2` keeps the previous `.raw` DDI inside `/var/lib/extensions/nvidia-dgx.raw.v/`. To roll back, delete the newer `.raw` file and run `sudo systemd-sysext --image-policy=root=signed refresh`.

## Architecture & Compatibility Notes

- **Zero `/etc`, zero `/usr/sbin`, zero host `IMAGE_ID`/`IMAGE_VERSION`:** follows systemd 262 DDI best practices (`extension-release.nvidia-dgx` uses `ID=_any`, `SYSEXT_ID`, `SYSEXT_VERSION_ID`, `SYSEXT_SCOPE=system`, `EXTENSION_RELOAD_MANAGER=1`; `/etc` defaults seed via `tmpfiles.d` `C` rules; CUDA env vars live in `/usr/lib/environment.d/60-cuda.conf`).
- **Host driver requirement:** GPU execution requires `dakota-nvidia` or `dakota-nvidia-gaming` (this sysext does not ship kernel modules or userspace GL/Vulkan drivers).
- **Build on `exo`:** `just exo-build` builds via BuildGrid RE, ABI-checks on `dakota:testing`, packs & signs, pushes to local Zot, and publishes the GitHub Release.
