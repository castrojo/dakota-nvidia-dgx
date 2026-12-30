#!/usr/bin/env bash
# Ephemeral dm-verity packaging smoke test (run in CI or container, never localhost).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir -p \
  "$tmp/stage/usr/bin" \
  "$tmp/stage/usr/lib/x86_64-linux-gnu" \
  "$tmp/stage/usr/lib/systemd/system" \
  "$tmp/stage/usr/lib/systemd/system-preset" \
  "$tmp/stage/usr/lib/tmpfiles.d" \
  "$tmp/stage/usr/lib/udev/rules.d" \
  "$tmp/stage/usr/lib/environment.d" \
  "$tmp/stage/usr/lib/extension-release.d"

for f in nvcc nvidia-ctk nvidia-container-runtime dcgmi nv-hostengine nvtop lshw nvidia-mig-parted tuned; do
  printf '#!/bin/sh\n' > "$tmp/stage/usr/bin/$f"
  chmod 0755 "$tmp/stage/usr/bin/$f"
done

install -Dm755 files/nvidia-dgx/nvidia-dgx-status "$tmp/stage/usr/bin/nvidia-dgx-status"

for lib in libcudart.so.13 libcublas.so.13 libcudnn.so.9 libnccl.so.2 libdcgm.so.4 libnvidia-container.so.1; do
  touch "$tmp/stage/usr/lib/x86_64-linux-gnu/$lib"
done

touch "$tmp/stage/usr/lib/systemd/system/nvidia-dcgm.service"
touch "$tmp/stage/usr/lib/systemd/system/tuned.service"
cp files/nvidia-dgx/80-nvidia-dgx.preset "$tmp/stage/usr/lib/systemd/system-preset/80-nvidia-dgx.preset"
cp files/nvidia-dgx/nvidia-dgx.tmpfiles.conf "$tmp/stage/usr/lib/tmpfiles.d/nvidia-dgx.conf"
cp files/nvidia-dgx/71-nvidia-ctk.rules "$tmp/stage/usr/lib/udev/rules.d/71-nvidia-ctk.rules"
cp files/nvidia-dgx/60-cuda.conf "$tmp/stage/usr/lib/environment.d/60-cuda.conf"
install -Dm644 files/nvidia-dgx/cuda.sh "$tmp/stage/usr/share/nvidia-dgx/etc/profile.d/cuda.sh"
install -Dm644 files/nvidia-dgx/dcgm-exporter.container "$tmp/stage/usr/share/nvidia-dgx/quadlets/dcgm-exporter.container"
install -Dm644 files/nvidia-dgx/nvidia-dgx.Brewfile "$tmp/stage/usr/share/ublue-os/homebrew/preinstall.d/nvidia-dgx.Brewfile"
install -Dm755 scripts/menu-entry.sh "$tmp/stage/usr/libexec/nvidia-dgx-menu"
install -Dm755 files/nvidia-dgx/50-nvidia-dgx-menu.sh "$tmp/stage/usr/share/ublue-os/user-setup.hooks.d/50-nvidia-dgx-menu.sh"
install -Dm644 files/nvidia-dgx/nvidia-dgx-menu.service "$tmp/stage/usr/lib/systemd/user/nvidia-dgx-menu.service"
mkdir -p "$tmp/stage/usr/lib/systemd/user/graphical-session.target.wants"
ln -sf ../nvidia-dgx-menu.service "$tmp/stage/usr/lib/systemd/user/graphical-session.target.wants/nvidia-dgx-menu.service"

python3 scripts/build-docs.py --docs-dir docs --version v0.0.0 \
  --output "$tmp/stage/usr/share/doc/nvidia-dgx/index.html"
install -d -m 0755 "$tmp/stage/usr/share/doc/nvidia-dgx/runbooks/workloads"
install -m 0644 docs/*.md "$tmp/stage/usr/share/doc/nvidia-dgx/runbooks/"
install -m 0644 docs/workloads/*.md "$tmp/stage/usr/share/doc/nvidia-dgx/runbooks/workloads/"

printf 'ID=_any\nARCHITECTURE=x86-64\nSYSEXT_SCOPE=system\nSYSEXT_ID=nvidia-dgx\nSYSEXT_VERSION_ID=0.0.0\nEXTENSION_RELOAD_MANAGER=1\n' \
  > "$tmp/stage/usr/lib/extension-release.d/extension-release.nvidia-dgx"

openssl req -x509 -newkey rsa:3072 -sha256 -days 1 -nodes \
  -subj '/CN=Test Verity' -keyout "$tmp/test.key" -out "$tmp/test.crt" 2>/dev/null

DGX_SYSEXT_VERSION=v0.0.0 TARGET_ARCH=x86-64 STAGE_DIR="$tmp/stage" OUT_DIR="$tmp/out" \
  OUT_RAW="$tmp/out/nvidia-dgx-0.0.0-x86-64.raw" \
  VERITY_SIGNING_KEY="$tmp/test.key" VERITY_SIGNING_CERT="$tmp/test.crt" \
  ./scripts/pack-sysext.sh

./scripts/verify-sysext.sh "$tmp/out/nvidia-dgx-0.0.0-x86-64.raw" "$tmp/test.crt"

# Companion OpenShell sysext packaging smoke test
mkdir -p \
  "$tmp/stage-openshell/usr/bin" \
  "$tmp/stage-openshell/usr/libexec/openshell" \
  "$tmp/stage-openshell/usr/lib/systemd/user" \
  "$tmp/stage-openshell/usr/lib/systemd/user-preset" \
  "$tmp/stage-openshell/usr/lib/extension-release.d" \
  "$tmp/stage-openshell/usr/share/openshell-gateway" \
  "$tmp/stage-openshell/usr/share/licenses/openshell"

for f in openshell openshell-gateway openshell-prover; do
  printf '#!/bin/sh\n' > "$tmp/stage-openshell/usr/bin/$f"
  chmod 0755 "$tmp/stage-openshell/usr/bin/$f"
done
printf '#!/bin/sh\n' > "$tmp/stage-openshell/usr/libexec/openshell/openshell-driver-podman"
chmod 0755 "$tmp/stage-openshell/usr/libexec/openshell/openshell-driver-podman"
install -Dm755 files/openshell/openshell-gateway-register \
  "$tmp/stage-openshell/usr/libexec/openshell/openshell-gateway-register"
install -Dm644 files/openshell/openshell-gateway.service \
  "$tmp/stage-openshell/usr/lib/systemd/user/openshell-gateway.service"
install -Dm644 files/openshell/80-openshell.preset \
  "$tmp/stage-openshell/usr/lib/systemd/user-preset/80-openshell.preset"
install -Dm644 files/openshell/gateway.toml.default \
  "$tmp/stage-openshell/usr/share/openshell-gateway/gateway.toml.default"
touch "$tmp/stage-openshell/usr/share/licenses/openshell/LICENSE"
touch "$tmp/stage-openshell/usr/share/licenses/openshell/THIRD-PARTY-NOTICES"

printf 'ID=_any\nARCHITECTURE=x86-64\nSYSEXT_SCOPE=system\nSYSEXT_ID=openshell\nSYSEXT_VERSION_ID=0.0.0\nEXTENSION_RELOAD_MANAGER=1\n' \
  > "$tmp/stage-openshell/usr/lib/extension-release.d/extension-release.openshell"

IMAGE_NAME=openshell DGX_SYSEXT_VERSION=v0.0.0 TARGET_ARCH=x86-64 \
  STAGE_DIR="$tmp/stage-openshell" OUT_DIR="$tmp/out" \
  OUT_RAW="$tmp/out/openshell-0.0.0-x86-64.raw" \
  VERITY_SIGNING_KEY="$tmp/test.key" VERITY_SIGNING_CERT="$tmp/test.crt" \
  ./scripts/pack-sysext.sh

./scripts/verify-sysext.sh "$tmp/out/openshell-0.0.0-x86-64.raw" "$tmp/test.crt"
