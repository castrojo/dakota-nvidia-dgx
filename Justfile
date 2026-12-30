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
    sudo systemctl reload dbus.service 2>/dev/null || sudo systemctl reload dbus-broker.service 2>/dev/null || true

    # Turn on the DGX workstation stack (CDI, DCGM, persistenced, TuneD)
    sudo systemctl stop power-profiles-daemon.service 2>/dev/null || true
    sudo systemctl enable --now \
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
    ExecStartPost=-/usr/bin/systemctl --no-block start nvidia-cdi-refresh.path nvidia-cdi-refresh.service nvidia-dcgm.service nvidia-persistenced.service tuned.service tuned-ppd.service
    EOF
    sudo systemctl daemon-reload

    # Integrate CUDA env, llmman (brew-preinstall), and command menu live without relogin
    ./scripts/session-integrate.sh install

    echo ""
    echo "NVIDIA DGX sysext installed and active (CUDA, cuDNN, NCCL, CDI, DCGM, persistenced, TuneD, llmman)."
    echo "Offline docs are available now from 'NVidia Documentation' in the command menu."
    echo "No logout/relogin needed: new terminals pick up CUDA and llmman automatically."
    echo "For an already-open terminal, run: source /etc/profile.d/cuda.sh"
    echo "Optional: enable automatic signed updates with:"
    echo "  sudo systemctl enable --now systemd-sysupdate-update.timer"

# Remove the NVIDIA DGX sysext from Dakota
uninstall:
    #!/usr/bin/env bash
    set -euo pipefail
    sudo rm -f /etc/systemd/system/systemd-sysext.service.d/50-nvidia-dgx.conf
    sudo rmdir /etc/systemd/system/systemd-sysext.service.d 2>/dev/null || true
    sudo systemctl disable --now \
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
    # Reconcile menu, brew-preinstall (after unmerge so nvidia-dgx.Brewfile is gone), and live env
    ./scripts/session-integrate.sh uninstall
    echo "NVIDIA DGX sysext removed (power-profiles-daemon restored; user data and /etc edits preserved)."

# Build the self-contained single-file offline HTML docs into dist/docs/index.html
docs:
    python3 scripts/build-docs.py --docs-dir docs --version "{{version}}" --output dist/docs/index.html

# Validate docs links, Runme cell names/tags, bash syntax, and forbidden terms (safe on localhost)
docs-validate:
    ./scripts/test-docs-runme.sh --mode=validate

# Run no-GPU Runme CI checks (container manifests and Quadlet dry-runs)
test-docs-ci:
    ./scripts/test-docs-runme.sh --mode=ci

# Run real-GPU Runme Hero Workload smoke tests on an NVIDIA workstation (default tag: gpu-smoke)
test-workloads tag="gpu-smoke":
    ./scripts/test-docs-runme.sh --mode=gpu --tag="{{tag}}"

# Add "NVidia Documentation" under "Documentation" in the current user's command menu
menu-install:
    ./scripts/menu-entry.sh install

# Remove "NVidia Documentation" from the current user's command menu
menu-uninstall:
    ./scripts/menu-entry.sh uninstall

# Static shell & Python validation (safe on localhost)
lint:
    bash -n scripts/*.sh files/nvidia-dgx/nvidia-dgx-status
    if command -v shellcheck >/dev/null 2>&1; then shellcheck scripts/*.sh files/nvidia-dgx/nvidia-dgx-status; fi
    python3 -m py_compile scripts/build-docs.py scripts/update-sources.py
    python3 scripts/build-docs.py --docs-dir docs --check
    python3 scripts/update-sources.py --check-pins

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
