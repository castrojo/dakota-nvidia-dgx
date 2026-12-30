set shell := ["bash", "-euo", "pipefail", "-c"]

version := `tr -d '[:space:]' < VERSION`

default:
    @just --list

# Install and enable the signed NVIDIA DGX sysext on Dakota
install:
    #!/usr/bin/env bash
    set -euo pipefail
    sudo install -d /etc/verity.d /etc/sysupdate.nvidia-dgx.d /etc/systemd

    # Install dm-verity certificate
    sudo install -m 0644 keys/nvidia-dgx-sysext-verity.crt /etc/verity.d/nvidia-dgx-sysext-verity.crt

    # Append OpenPGP metadata key idempotently without clobbering existing sysext keys
    if [ -f /etc/systemd/import-pubring.gpg ] && [ ! -f /etc/systemd/import-pubring.pgp ]; then
      KEYRING=/etc/systemd/import-pubring.gpg
    else
      KEYRING=/etc/systemd/import-pubring.pgp
    fi
    FPR="$(gpg --show-keys --with-colons keys/nvidia-dgx-sysext-gpg.pgp | awk -F: '/^fpr:/{print $10; exit}')"
    if [ -s "$KEYRING" ] && gpg --show-keys --with-colons "$KEYRING" 2>/dev/null | grep -qxF "fpr:::::::::${FPR}:"; then
      echo "OpenPGP key ${FPR} already present in ${KEYRING}."
    else
      sudo tee -a "$KEYRING" < keys/nvidia-dgx-sysext-gpg.pgp >/dev/null
      echo "Added OpenPGP key ${FPR} to ${KEYRING}."
    fi

    # Install systemd-sysupdate component and transfer definitions
    sudo install -m 0644 sysupdate.nvidia-dgx.component /etc/sysupdate.nvidia-dgx.component
    sudo install -m 0644 sysupdate.nvidia-dgx.d/50-nvidia-dgx.transfer /etc/sysupdate.nvidia-dgx.d/50-nvidia-dgx.transfer

    # Download, verify, enable systemd-sysext, and merge
    sudo /usr/lib/systemd/systemd-sysupdate --component=nvidia-dgx update
    sudo systemctl enable --now systemd-sysext.service
    sudo systemd-sysext --image-policy=root=signed refresh

    # Apply safe post-merge host refreshes
    sudo systemd-sysusers
    sudo systemd-tmpfiles --create /usr/lib/tmpfiles.d/nvidia-dgx.conf
    sudo udevadm control --reload-rules
    sudo udevadm trigger
    sudo ldconfig

    # Turn on the full DGX workstation stack (Docker socket, CDI, DCGM, persistenced, TuneD)
    sudo usermod -aG docker "$USER"
    sudo systemctl stop power-profiles-daemon.service 2>/dev/null || true
    sudo systemctl enable --now \
      docker.socket \
      nvidia-cdi-refresh.path \
      nvidia-dcgm.service \
      nvidia-persistenced.service \
      tuned.service \
      tuned-ppd.service
    sudo systemctl start nvidia-cdi-refresh.service || true

    # Ensure PID 1 starts enabled DGX units after systemd-sysext merges on every reboot
    sudo install -d /etc/systemd/system/systemd-sysext.service.d
    sudo tee /etc/systemd/system/systemd-sysext.service.d/50-nvidia-dgx.conf >/dev/null <<'EOF'
    [Service]
    ExecStartPost=-/usr/bin/systemctl --no-block start docker.socket nvidia-cdi-refresh.path nvidia-cdi-refresh.service nvidia-dcgm.service nvidia-persistenced.service tuned.service tuned-ppd.service
    EOF
    sudo systemctl daemon-reload

    echo ""
    echo "NVIDIA DGX sysext installed and active (Docker socket, CDI, DCGM, persistenced, TuneD)."
    echo "Note: Log out and back in once (or run 'newgrp docker') for non-sudo docker and CUDA env vars."
    echo "Optional: enable automatic signed updates with:"
    echo "  sudo systemctl enable --now systemd-sysupdate-update.timer"

# Remove the NVIDIA DGX sysext from Dakota
uninstall:
    #!/usr/bin/env bash
    set -euo pipefail
    sudo rm -f /etc/systemd/system/systemd-sysext.service.d/50-nvidia-dgx.conf
    sudo rmdir /etc/systemd/system/systemd-sysext.service.d 2>/dev/null || true
    sudo systemctl disable --now \
      docker.socket docker.service containerd.service \
      nvidia-cdi-refresh.path nvidia-cdi-refresh.service \
      nvidia-dcgm.service nvidia-persistenced.service \
      tuned.service tuned-ppd.service 2>/dev/null || true
    sudo systemd-sysext unmerge
    sudo rm -rf \
      /var/lib/extensions/nvidia-dgx.raw.v \
      /etc/sysupdate.nvidia-dgx.component \
      /etc/sysupdate.nvidia-dgx.d \
      /etc/verity.d/nvidia-dgx-sysext-verity.crt
    sudo systemd-sysext refresh
    sudo systemctl daemon-reload
    sudo systemctl start power-profiles-daemon.service 2>/dev/null || true
    sudo udevadm control --reload-rules
    sudo ldconfig
    echo "NVIDIA DGX sysext removed (power-profiles-daemon restored; user data and /etc edits preserved)."

# Static shell & Python validation (safe on localhost)
lint:
    bash -n scripts/*.sh
    if command -v shellcheck >/dev/null 2>&1; then shellcheck scripts/*.sh; fi
    python3 -m py_compile scripts/update-sources.py
    python3 scripts/update-sources.py --check-pins

# Submit build, Dakota ABI verification, signing & publish workflow to exo
exo-build ref="main" publish="true":
    argo submit -n argo exo/build-workflow.yaml -p ref="{{ref}}" -p publish-github-release="{{publish}}" --watch

# Pack staged rootfs into a signed or unsigned EROFS + dm-verity sysext DDI
package key="" cert="":
    VERITY_SIGNING_KEY="{{key}}" VERITY_SIGNING_CERT="{{cert}}" ./scripts/pack-sysext.sh

# Verify a built .raw sysext image
verify raw cert="":
    ./scripts/verify-sysext.sh "{{raw}}" "{{cert}}"

# Ephemeral dm-verity packaging smoke test (run in CI or cluster, never localhost)
test-repart:
    #!/usr/bin/env bash
    set -euo pipefail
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
    for f in nvcc docker dockerd nvidia-ctk nvidia-container-runtime dcgmi nv-hostengine nvtop lshw tuned; do
      printf '#!/bin/sh\n' > "$tmp/stage/usr/bin/$f"
      chmod 0755 "$tmp/stage/usr/bin/$f"
    done
    for lib in libcudart.so.13 libcublas.so.13 libcudnn.so.9 libnccl.so.2 libdcgm.so.4 libnvidia-container.so.1; do
      touch "$tmp/stage/usr/lib/x86_64-linux-gnu/$lib"
    done
    touch "$tmp/stage/usr/lib/systemd/system/docker.socket"
    touch "$tmp/stage/usr/lib/systemd/system/nvidia-dcgm.service"
    touch "$tmp/stage/usr/lib/systemd/system/tuned.service"
    cp files/nvidia-dgx/80-nvidia-dgx.preset "$tmp/stage/usr/lib/systemd/system-preset/80-nvidia-dgx.preset"
    cp files/nvidia-dgx/nvidia-dgx.tmpfiles.conf "$tmp/stage/usr/lib/tmpfiles.d/nvidia-dgx.conf"
    cp files/nvidia-dgx/71-nvidia-ctk.rules "$tmp/stage/usr/lib/udev/rules.d/71-nvidia-ctk.rules"
    cp files/nvidia-dgx/60-cuda.conf "$tmp/stage/usr/lib/environment.d/60-cuda.conf"
    printf 'ID=_any\nARCHITECTURE=x86-64\nSYSEXT_SCOPE=system\nSYSEXT_ID=nvidia-dgx\nSYSEXT_VERSION_ID=0.0.0\nEXTENSION_RELOAD_MANAGER=1\n' \
      > "$tmp/stage/usr/lib/extension-release.d/extension-release.nvidia-dgx"
    openssl req -x509 -newkey rsa:3072 -sha256 -days 1 -nodes \
      -subj '/CN=Test Verity' -keyout "$tmp/test.key" -out "$tmp/test.crt" 2>/dev/null
    DGX_SYSEXT_VERSION=v0.0.0 TARGET_ARCH=x86-64 STAGE_DIR="$tmp/stage" OUT_DIR="$tmp/out" \
      OUT_RAW="$tmp/out/nvidia-dgx-0.0.0-x86-64.raw" \
      VERITY_SIGNING_KEY="$tmp/test.key" VERITY_SIGNING_CERT="$tmp/test.crt" \
      ./scripts/pack-sysext.sh
    ./scripts/verify-sysext.sh "$tmp/out/nvidia-dgx-0.0.0-x86-64.raw" "$tmp/test.crt"
