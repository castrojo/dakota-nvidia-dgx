---
title: Installation & Removal
section: Operations & Reference
description: "Install, manually deploy, or remove the nvidia-dgx and openshell sysexts."
order: 32
runme:
  version: v3
skipPrompts: true
---

# Installation & Removal

Requires a Project Bluefin NVIDIA image (`dakota-nvidia` or `dakota-nvidia-gaming`).

```bash {"name":"install-check-driver","tag":"gpu-smoke,install","interactive":"false"}
nvidia-smi
```

## Quick Install

```bash {"name":"install-quick","tag":"install","excludeFromRunAll":"true","interactive":"false"}
git clone https://github.com/castrojo/dakota-nvidia-dgx.git
cd dakota-nvidia-dgx
just install
```

Open a new terminal (or run `source /etc/profile.d/cuda.sh` in an existing shell).

## Manual Install (Without Cloning)

```bash {"name":"install-manual","tag":"install","excludeFromRunAll":"true","interactive":"false"}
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

## Standalone OpenShell & Uninstalling

```bash {"name":"install-openshell-only","tag":"install","excludeFromRunAll":"true","interactive":"false"}
cd dakota-nvidia-dgx
just install-openshell
# Remove only OpenShell:
# just uninstall-openshell
```

```bash {"name":"install-uninstall","tag":"install","excludeFromRunAll":"true","interactive":"false"}
cd dakota-nvidia-dgx
just uninstall
```

User data (`~/.config/openshell/`, `~/.local/state/openshell/`) and `/etc` edits are preserved.
