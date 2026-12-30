# dakota-nvidia-dgx

Signed `systemd-sysext` (EROFS + `dm-verity` DDI) of the **NVIDIA DGX workstation stack** for [Project Bluefin](https://github.com/projectbluefin/dakota) (`x86-64`).

## Contents

| Component | Version | Purpose |
|---|---|---|
| CUDA Toolkit + Math Libs | `13.5.1` | `nvcc`, `ptxas`, `nvlink`, `compute-sanitizer`, `cudart`, `cuBLAS`, `cuFFT`, `cuRAND`, `cuSOLVER`, `cuSPARSE` |
| GPUDirect Storage (GDS) Lib | `1.20.1.14` | `libcufile.so.0`, `libcufile_rdma.so.1`, `/etc/cufile.json` template |
| cuDNN | `9.29.0` | Deep neural network primitives (`libcudnn*.so.9`) |
| NCCL | `2.32.7` | Multi-GPU collective communications (`libnccl.so.2`) |
| NVIDIA Container Toolkit | `v1.20.3` | `nvidia-ctk`, `nvidia-container-runtime`, `nvidia-container-cli`, `nvidia-cdi-hook` |
| DCGM | `4.8.0` | `dcgmi`, `nv-hostengine`, `libdcgm.so.4`, plus rootless Podman Quadlet template (`dcgm-exporter.container`) |
| MIG Partition Editor | `v0.15.2` | `nvidia-mig-parted` + default config under `/usr/share/nvidia-mig-manager/` |
| Utilities & Tuning | `4.0.0` / `T.00.07` / `2.29.0` | `nvtop`, `lshw`, `nvidia-dgx-status`, `TuneD` (`nvidia-base`, `dakota-nvidia-workstation`, `nvidia-workstation-performance`, `nvidia-low-latency`, `tuned-ppd`) |
| Local AI & Runbooks CLI | `brew-preinstall` | `llmman` and `runme` via NVIDIA-only `/usr/share/ublue-os/homebrew/preinstall.d/nvidia-dgx.Brewfile` |
| Offline Docs & Runbooks | `VERSION` | Self-contained searchable web guide (`/usr/share/doc/nvidia-dgx/index.html`) and Runme-executable Hero Workloads (`/usr/share/doc/nvidia-dgx/runbooks/`) |

The NVIDIA kernel driver stays on the host (`dakota-nvidia` / `dakota-nvidia-gaming`). Docker, `libnpp`, `libnvjpeg`, and `cuda-gdb` are omitted to keep the signed DDI under GitHub Releases' 2 GiB single-asset limit (Podman + CDI works out of the box on Dakota). Installing via `just install` turns the DGX workstation stack on out of the box (CDI auto-refresh, DCGM, persistenced, and TuneD `dakota-nvidia-workstation` via `tuned-ppd`), and `just uninstall` cleanly restores `power-profiles-daemon`.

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
- Swaps `power-profiles-daemon` for `tuned-ppd`, enables and starts `nvidia-cdi-refresh.path`, `nvidia-dcgm.service`, `nvidia-persistenced.service`, `tuned.service`, and `tuned-ppd.service`, triggers `nvidia-cdi-refresh.service`, and adds a `systemd-sysext.service.d/50-nvidia-dgx.conf` drop-in so those units auto-start after every reboot.
- Runs `scripts/session-integrate.sh install` (no logout/relogin needed): pushes CUDA & Homebrew env vars into the live `systemd --user` / D-Bus session, triggers `brew-preinstall` immediately so `llmman` and `runme` install right away, and adds **NVidia Documentation** right under **Documentation** in the GNOME command menu.

No logout/relogin is required: new terminals pick up CUDA, `llmman`, and `runme` automatically (in an already-open terminal, run `source /etc/profile.d/cuda.sh`). Podman CDI works out of the box.

To preview, validate, or test the Runme-backed Hero Workloads docs:

```bash
just docs
just docs-validate
just test-workloads          # runs tag=gpu-smoke on an NVIDIA workstation
```

To remove and restore `power-profiles-daemon` (and drop the command menu entry):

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
sudo systemctl reload dbus.service 2>/dev/null || sudo systemctl reload dbus-broker.service 2>/dev/null || true
sudo systemctl stop power-profiles-daemon.service 2>/dev/null || true
sudo systemctl enable --now \
  nvidia-cdi-refresh.path \
  nvidia-dcgm.service \
  nvidia-persistenced.service \
  tuned.service \
  tuned-ppd.service
sudo systemctl start nvidia-cdi-refresh.service || true
sudo install -d /etc/systemd/system/systemd-sysext.service.d
sudo tee /etc/systemd/system/systemd-sysext.service.d/50-nvidia-dgx.conf >/dev/null <<'EOF'
[Service]
ExecStartPost=-/usr/bin/systemctl --no-block start nvidia-cdi-refresh.path nvidia-cdi-refresh.service nvidia-dcgm.service nvidia-persistenced.service tuned.service tuned-ppd.service
EOF
sudo systemctl daemon-reload
systemctl --user start brew-preinstall.service 2>/dev/null || true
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
