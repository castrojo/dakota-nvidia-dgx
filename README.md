# dakota-nvidia-dgx

Signed `systemd-sysext` DDIs (EROFS + `dm-verity`) for **Project Bluefin** (`x86-64`): `nvidia-dgx` and companion `openshell`.

## Contents

| Sysext | Component | Version | Payload |
| --- | --- | --- | --- |
| `nvidia-dgx` | CUDA Toolkit + Math Libs | `13.5.1` | `nvcc`, `ptxas`, `nvlink`, `compute-sanitizer`, `cudart`, `cuBLAS`, `cuFFT`, `cuRAND`, `cuSOLVER`, `cuSPARSE` |
| `nvidia-dgx` | GPUDirect Storage (GDS) Lib | `1.20.1.14` | `libcufile.so.0`, `libcufile_rdma.so.1`, `/etc/cufile.json` template |
| `nvidia-dgx` | cuDNN / NCCL | `9.29.0` / `2.32.7` | `libcudnn*.so.9`, `libnccl.so.2` |
| `nvidia-dgx` | NVIDIA Container Toolkit | `v1.20.3` | `nvidia-ctk`, `nvidia-container-runtime`, `nvidia-container-cli`, `nvidia-cdi-hook` |
| `nvidia-dgx` | DCGM / MIG | `4.8.0` / `v0.15.2` | `dcgmi`, `nv-hostengine`, `libdcgm.so.4`, `dcgm-exporter.container`, `nvidia-mig-parted` |
| `nvidia-dgx` | Utilities & Tuning | `4.0.0` / `T.00.07` / `2.29.0` | `nvtop`, `lshw`, `nvidia-dgx-status`, `TuneD` + `tuned-ppd` |
| `nvidia-dgx` | CLI & Offline Docs | `brew-preinstall` / `VERSION` | `llmman` + `runme` Brewfile, `/usr/share/doc/nvidia-dgx/` |
| `openshell` | **OpenShell (CNCF Sandbox)** | `v0.1.12` | `openshell`, `openshell-gateway`, `openshell-prover`, `openshell-driver-podman`, user systemd unit, default Podman config |

The NVIDIA kernel driver stays on the host (`dakota-nvidia` / `dakota-nvidia-gaming`). `libnpp`, `libnvjpeg`, and `cuda-gdb` are omitted to keep `nvidia-dgx` under GitHub Releases' 2 GiB asset limit; use `nvcr.io/nvidia/cuda:13.5.1-devel-ubuntu26.04` via rootless Podman + CDI.

## Install & Remove

```bash
git clone https://github.com/castrojo/dakota-nvidia-dgx.git
cd dakota-nvidia-dgx
just install
```

Standalone `openshell` companion sysext:

```bash
just install-openshell
just uninstall-openshell
```

Remove both sysexts (restores `power-profiles-daemon`, preserves user data and `/etc` edits):

```bash
just uninstall
```

Docs and Runme checks:

```bash
just docs
just docs-validate
just test-workloads
```

## Manual Install (Without Cloning)

```bash
RELEASE_URL="https://github.com/castrojo/dakota-nvidia-dgx/releases/latest/download"
sudo install -d /etc/verity.d /etc/sysupdate.nvidia-dgx.d /etc/sysupdate.openshell.d /etc/systemd
curl -fsSL "$RELEASE_URL/nvidia-dgx-sysext-verity.crt" | sudo tee /etc/verity.d/nvidia-dgx-sysext-verity.crt >/dev/null
if [ -f /etc/systemd/import-pubring.gpg ] && [ ! -f /etc/systemd/import-pubring.pgp ]; then
  KEYRING=/etc/systemd/import-pubring.gpg
else
  KEYRING=/etc/systemd/import-pubring.pgp
fi
curl -fsSL "$RELEASE_URL/nvidia-dgx-sysext-gpg.pgp" | sudo tee -a "$KEYRING" >/dev/null
curl -fsSL "$RELEASE_URL/sysupdate.nvidia-dgx.component" | sudo tee /etc/sysupdate.nvidia-dgx.component >/dev/null
curl -fsSL "$RELEASE_URL/50-nvidia-dgx.transfer" | sudo tee /etc/sysupdate.nvidia-dgx.d/50-nvidia-dgx.transfer >/dev/null
curl -fsSL "$RELEASE_URL/sysupdate.openshell.component" | sudo tee /etc/sysupdate.openshell.component >/dev/null
curl -fsSL "$RELEASE_URL/50-openshell.transfer" | sudo tee /etc/sysupdate.openshell.d/50-openshell.transfer >/dev/null
sudo /usr/lib/systemd/systemd-sysupdate --component=nvidia-dgx update
sudo /usr/lib/systemd/systemd-sysupdate --component=openshell update
sudo systemctl enable --now systemd-sysext.service systemd-sysupdate-update.timer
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
systemctl --user daemon-reload
systemctl --user enable --now podman.socket openshell-gateway.service
systemctl --user start brew-preinstall.service 2>/dev/null || true
```

## Updates & Rollback

`just install` and `just install-openshell` enable `systemd-sysupdate-update.timer` automatically (and `just uninstall` disables it if no other `sysupdate` components remain).

```bash
updatectl list
sudo updatectl update component:nvidia-dgx
sudo updatectl update component:openshell
```

`InstancesMax=2` keeps the previous `.raw` under `/var/lib/extensions/<name>.raw.v/`. Delete the newer `.raw` and run `sudo systemd-sysext --image-policy=root=signed refresh` to roll back.
