set shell := ["bash", "-euo", "pipefail", "-c"]

version := `tr -d '[:space:]' < VERSION`

default:
    @just --list

# Install and enable the signed NVIDIA DGX and OpenShell sysexts on Dakota
install:
    #!/usr/bin/env bash
    set -euo pipefail
    sudo install -d /etc/verity.d /etc/sysupdate.nvidia-dgx.d /etc/sysupdate.openshell.d /etc/systemd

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

    # Install systemd-sysupdate component and transfer definitions (nvidia-dgx + openshell)
    sudo install -m 0644 sysupdate.nvidia-dgx.component /etc/sysupdate.nvidia-dgx.component
    sudo install -m 0644 sysupdate.nvidia-dgx.d/50-nvidia-dgx.transfer /etc/sysupdate.nvidia-dgx.d/50-nvidia-dgx.transfer
    sudo install -m 0644 sysupdate.openshell.component /etc/sysupdate.openshell.component
    sudo install -m 0644 sysupdate.openshell.d/50-openshell.transfer /etc/sysupdate.openshell.d/50-openshell.transfer

    # Download, verify, enable systemd-sysext + automatic update timer, and merge both sysexts
    sudo /usr/lib/systemd/systemd-sysupdate --component=nvidia-dgx update
    sudo /usr/lib/systemd/systemd-sysupdate --component=openshell update
    sudo systemctl enable --now systemd-sysext.service systemd-sysupdate-update.timer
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

    # Integrate CUDA env, llmman/runme (brew-preinstall), OpenShell gateway, and command menu live
    ./scripts/session-integrate.sh install

    echo ""
    echo "NVIDIA DGX + OpenShell sysexts installed and active."
    echo "Stack: CUDA, cuDNN, NCCL, CDI, DCGM, persistenced, TuneD, llmman, runme, OpenShell."
    echo "Offline docs are available now from 'NVidia Documentation' in the command menu."
    echo "No logout/relogin needed: new terminals pick up CUDA, llmman, and OpenShell automatically."
    echo "For an already-open terminal, run: source /etc/profile.d/cuda.sh"
    echo "Automatic signed updates enabled via systemd-sysupdate-update.timer."

# Remove the NVIDIA DGX and OpenShell sysexts from Dakota
uninstall:
    #!/usr/bin/env bash
    set -euo pipefail
    # Stop and disable OpenShell user service BEFORE unmerging so the unit is still visible
    ./scripts/session-integrate.sh uninstall --openshell-only
    sudo rm -f /etc/systemd/system/systemd-sysext.service.d/50-nvidia-dgx.conf
    sudo rmdir /etc/systemd/system/systemd-sysext.service.d 2>/dev/null || true
    sudo systemctl disable --now \
      nvidia-cdi-refresh.path nvidia-cdi-refresh.service \
      nvidia-dcgm.service nvidia-persistenced.service \
      tuned.service tuned-ppd.service 2>/dev/null || true
    sudo systemd-sysext unmerge
    sudo rm -rf \
      /var/lib/extensions/nvidia-dgx.raw.v \
      /var/lib/extensions/openshell.raw.v \
      /etc/sysupdate.nvidia-dgx.component \
      /etc/sysupdate.nvidia-dgx.d \
      /etc/sysupdate.openshell.component \
      /etc/sysupdate.openshell.d \
      /etc/verity.d/nvidia-dgx-sysext-verity.crt
    if ! compgen -G '/etc/sysupdate.*.component' >/dev/null && ! compgen -G '/etc/sysupdate.d/*.transfer' >/dev/null; then
      sudo systemctl disable --now systemd-sysupdate-update.timer 2>/dev/null || true
    fi
    sudo systemd-sysext refresh
    sudo systemctl daemon-reload
    sudo systemctl start power-profiles-daemon.service 2>/dev/null || true
    sudo udevadm control --reload-rules
    sudo ldconfig
    # Reconcile menu, brew-preinstall (after unmerge so nvidia-dgx.Brewfile is gone), and live env
    ./scripts/session-integrate.sh uninstall
    echo "NVIDIA DGX + OpenShell sysexts removed (power-profiles-daemon restored; user data and /etc edits preserved)."

# Install and enable only the standalone OpenShell companion sysext
install-openshell:
    #!/usr/bin/env bash
    set -euo pipefail
    sudo install -d /etc/verity.d /etc/sysupdate.openshell.d /etc/systemd
    sudo install -m 0644 keys/nvidia-dgx-sysext-verity.crt /etc/verity.d/nvidia-dgx-sysext-verity.crt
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
    sudo install -m 0644 sysupdate.openshell.component /etc/sysupdate.openshell.component
    sudo install -m 0644 sysupdate.openshell.d/50-openshell.transfer /etc/sysupdate.openshell.d/50-openshell.transfer
    sudo /usr/lib/systemd/systemd-sysupdate --component=openshell update
    sudo systemctl enable --now systemd-sysext.service systemd-sysupdate-update.timer
    sudo systemd-sysext --image-policy=root=signed refresh
    ./scripts/session-integrate.sh install --openshell-only
    echo "OpenShell sysext installed and active. Verify with: openshell status"

# Remove only the standalone OpenShell companion sysext (leaves nvidia-dgx intact)
uninstall-openshell:
    #!/usr/bin/env bash
    set -euo pipefail
    ./scripts/session-integrate.sh uninstall --openshell-only
    sudo systemd-sysext unmerge
    sudo rm -rf \
      /var/lib/extensions/openshell.raw.v \
      /etc/sysupdate.openshell.component \
      /etc/sysupdate.openshell.d
    if ! compgen -G '/etc/sysupdate.*.component' >/dev/null && ! compgen -G '/etc/sysupdate.d/*.transfer' >/dev/null; then
      sudo systemctl disable --now systemd-sysupdate-update.timer 2>/dev/null || true
    fi
    sudo systemd-sysext --image-policy=root=signed refresh
    echo "OpenShell sysext removed (user data in ~/.config/openshell and ~/.local/state/openshell preserved)."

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
    bash -n scripts/*.sh files/nvidia-dgx/nvidia-dgx-status files/nvidia-dgx/50-nvidia-dgx-menu.sh files/openshell/openshell-gateway-register
    if command -v shellcheck >/dev/null 2>&1; then shellcheck scripts/*.sh files/nvidia-dgx/nvidia-dgx-status files/nvidia-dgx/50-nvidia-dgx-menu.sh files/openshell/openshell-gateway-register; fi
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
    ./scripts/test-repart.sh
