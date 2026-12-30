---
title: Installation & Removal
section: Operations & Reference
description: Reference for what the installer configures, setting up additional Project Bluefin workstations, manual sysupdate installation, and clean removal.
order: 32
runme:
  version: v3
skipPrompts: true
---

# Installation & Removal

> **Info**
>
> If you opened this guide from the **NVidia Documentation** entry in your desktop menu, the `nvidia-dgx` sysext is **already installed and active** on this workstation. Use this page as a reference to see what `just install` configured, provision another Project Bluefin machine, install manually without cloning, or cleanly remove the sysext.

## Prerequisites

1. A Project Bluefin host running an NVIDIA image (`dakota-nvidia` or `dakota-nvidia-gaming`).
2. A working NVIDIA host driver:

```bash {"name":"install-check-driver","tag":"gpu-smoke,install","interactive":"false"}
nvidia-smi
```

> **Note**
>
> The sysext relies on the host image's signed open NVIDIA kernel modules and `libcuda.so.1` / `libnvidia-ml.so.1`. It does not function on non-NVIDIA images.

## Quick Install (Recommended)

Clone the repository and run the automated installer:

```bash {"name":"install-quick","tag":"install","excludeFromRunAll":"true","interactive":"false"}
git clone https://github.com/castrojo/dakota-nvidia-dgx.git
cd dakota-nvidia-dgx
just install
```

`just install` performs the complete setup:

- Installs the `dm-verity` certificate into `/etc/verity.d/nvidia-dgx-sysext-verity.crt`.
- Idempotently appends the OpenPGP key to `/etc/systemd/import-pubring.pgp` (or `.gpg` on test hosts).
- Installs the `systemd-sysupdate` component and transfer definitions.
- Downloads, verifies, and merges the signed DDI with `--image-policy=root=signed`.
- Runs `systemd-sysusers`, `systemd-tmpfiles --create /usr/lib/tmpfiles.d/nvidia-dgx.conf`, `udevadm`, `ldconfig`, and reloads D-Bus.
- Stops `power-profiles-daemon`, enables and starts `nvidia-cdi-refresh.path`, `nvidia-dcgm.service`, `nvidia-persistenced.service`, `tuned.service`, and `tuned-ppd.service`, and triggers `nvidia-cdi-refresh.service`.
- Installs a `systemd-sysext.service.d/50-nvidia-dgx.conf` drop-in so those services start automatically on every boot after the sysext merges.
- Pushes CUDA and Homebrew environment variables into your live `systemd --user` / D-Bus session (no logout/relogin required).
- Triggers `brew-preinstall` immediately so **`llmman`** and **`runme`** are installed via `/usr/share/ublue-os/homebrew/preinstall.d/nvidia-dgx.Brewfile`.
- Ships runnable Markdown notebooks at `/usr/share/doc/nvidia-dgx/runbooks/` alongside the offline HTML guide.
- Adds **NVidia Documentation** right under **Documentation** in your GNOME command menu.

Everything is active immediately — just open a new terminal (or run `source /etc/profile.d/cuda.sh` in an already-open shell).

## Manual Install (Without Cloning)

If you prefer not to clone the repository, install directly from the latest GitHub Release:

```bash {"name":"install-manual","tag":"install","excludeFromRunAll":"true","interactive":"false"}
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

# Trigger llmman and runme preinstall immediately in the current user session
systemctl --user start brew-preinstall.service 2>/dev/null || true
```

> **Tip**
>
> Open this documentation offline from your terminal at any time:
> `xdg-open /usr/share/doc/nvidia-dgx/index.html`

## Uninstalling

To remove the sysext, drop the command menu entry, and cleanly restore `power-profiles-daemon`:

```bash {"name":"install-uninstall","tag":"install","excludeFromRunAll":"true","interactive":"false"}
cd dakota-nvidia-dgx
just uninstall
```

Your user data and any custom files under `/etc` (such as custom TuneD profiles in `/etc/tuned/profiles/`) are preserved.
