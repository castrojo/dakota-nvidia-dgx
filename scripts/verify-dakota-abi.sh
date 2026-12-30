#!/usr/bin/env bash
# Run INSIDE a Project Bluefin Dakota container to verify ABI compatibility,
# zero unexpected /usr file collisions, shared library loading, and smoke tests.
set -euo pipefail

STAGE_DIR="${1:?Usage: verify-dakota-abi.sh <stage-dir>}"
if [ ! -d "$STAGE_DIR/usr" ]; then
  echo "ERROR: $STAGE_DIR/usr does not exist" >&2
  exit 1
fi

ARCH="$(uname -m)"
GNU_ARCH="${ARCH}-linux-gnu"
export LD_LIBRARY_PATH="$STAGE_DIR/usr/lib/${GNU_ARCH}${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

# Auto-detect sysext profile from extension-release.<id>
SYSEXT_NAME=""
for candidate in "$STAGE_DIR/usr/lib/extension-release.d"/extension-release.*; do
  [ -f "$candidate" ] || continue
  SYSEXT_NAME="${candidate##*extension-release.}"
  break
done
if [ -z "$SYSEXT_NAME" ]; then
  echo "ERROR: Missing $STAGE_DIR/usr/lib/extension-release.d/extension-release.*" >&2
  exit 1
fi

echo "=== Host OS ==="
cat /usr/lib/os-release
echo "=== Verifying sysext profile: ${SYSEXT_NAME} ==="

echo "=== Checking for forbidden paths ==="
for forbidden in "$STAGE_DIR/etc" "$STAGE_DIR/usr/sbin" "$STAGE_DIR/usr/lib/os-release" "$STAGE_DIR/usr/share/glib-2.0/schemas"; do
  if [ -e "$forbidden" ]; then
    echo "ERROR: Forbidden path in stage: $forbidden" >&2
    exit 1
  fi
done

echo "=== Checking for /usr file collisions against Dakota ==="
collisions=0
while IFS= read -r -d '' file; do
  rel="${file#"$STAGE_DIR"}"
  if [ -e "$rel" ] || [ -L "$rel" ]; then
    case "$rel" in
      /usr/bin/nvidia-ctk|/usr/bin/nvidia-cdi-hook|/usr/lib/systemd/system/nvidia-cdi-refresh.service|/usr/lib/systemd/system/nvidia-cdi-refresh.path)
        echo "ALLOWED OVERLAY (dakota-nvidia): $rel"
        continue
        ;;
    esac
    echo "COLLISION: $rel already exists in Dakota!" >&2
    collisions=$((collisions + 1))
  fi
done < <(find "$STAGE_DIR/usr" \( -type f -o -type l \) -print0)
if [ "$collisions" -gt 0 ]; then
  echo "ERROR: Found $collisions unexpected file collisions with Dakota /usr" >&2
  exit 1
fi
echo "Zero unexpected /usr file collisions."

echo "=== Checking ldd for ELF binaries in /usr/bin and /usr/libexec/openshell ==="
missing=0
scan_dirs=("$STAGE_DIR/usr/bin")
if [ -d "$STAGE_DIR/usr/libexec/openshell" ]; then
  scan_dirs+=("$STAGE_DIR/usr/libexec/openshell")
fi
while IFS= read -r -d '' obj; do
  if [ "$(od -An -tx1 -N4 "$obj" 2>/dev/null | tr -d ' \n')" = "7f454c46" ]; then
    if out="$(ldd "$obj" 2>&1)"; then
      unresolved="$(grep 'not found' <<< "$out" | grep -vE '^\s*(libcuda\.so\.1|libnvidia-ml\.so\.1)\s=>' || true)"
      if [ -n "$unresolved" ]; then
        echo "MISSING LIB in $obj:" >&2
        echo "$unresolved" >&2
        missing=$((missing + 1))
      fi
    fi
  fi
done < <(find "${scan_dirs[@]}" -maxdepth 1 -type f -print0 2>/dev/null)
if [ "$missing" -gt 0 ]; then
  echo "ERROR: $missing binaries have unresolved shared libraries on Dakota" >&2
  exit 1
fi
echo "All scanned ELF binaries resolve cleanly (allowing host driver libcuda.so.1/libnvidia-ml.so.1)."

case "$SYSEXT_NAME" in
  nvidia-dgx)
    echo "=== Smoke-testing --version ==="
    "$STAGE_DIR/usr/bin/nvcc" --version
    "$STAGE_DIR/usr/bin/nvidia-ctk" --version
    "$STAGE_DIR/usr/bin/dcgmi" --version || true
    "$STAGE_DIR/usr/bin/nvtop" --version
    "$STAGE_DIR/usr/bin/lshw" -version || true
    "$STAGE_DIR/usr/bin/nvidia-mig-parted" --version || true
    bash -n "$STAGE_DIR/usr/bin/nvidia-dgx-status"
    PYTHONPATH="$STAGE_DIR/usr/lib/tuned/lib${PYTHONPATH:+:$PYTHONPATH}" python3 "$STAGE_DIR/usr/lib/tuned/lib/tuned-entry.py" --version

    echo "=== Checking host integration files ==="
    test -f "$STAGE_DIR/usr/lib/systemd/system/nvidia-dcgm.service"
    test -f "$STAGE_DIR/usr/lib/systemd/system/tuned.service"
    test -f "$STAGE_DIR/usr/lib/systemd/system-preset/80-nvidia-dgx.preset"
    test -f "$STAGE_DIR/usr/lib/tmpfiles.d/nvidia-dgx.conf"
    test -f "$STAGE_DIR/usr/lib/udev/rules.d/71-nvidia-ctk.rules"
    test -f "$STAGE_DIR/usr/lib/environment.d/60-cuda.conf"
    test -f "$STAGE_DIR/usr/share/nvidia-dgx/etc/profile.d/cuda.sh"
    test -f "$STAGE_DIR/usr/share/nvidia-dgx/quadlets/dcgm-exporter.container"
    test -f "$STAGE_DIR/usr/share/ublue-os/homebrew/preinstall.d/nvidia-dgx.Brewfile"
    test -f "$STAGE_DIR/usr/share/doc/nvidia-dgx/index.html"
    test -f "$STAGE_DIR/usr/share/doc/nvidia-dgx/runbooks/01-overview.md"
    test -f "$STAGE_DIR/usr/share/doc/nvidia-dgx/runbooks/05-openshell-sandboxes.md"
    test -f "$STAGE_DIR/usr/share/doc/nvidia-dgx/runbooks/workloads/00-workload-catalog.md"
    test -f "$STAGE_DIR/usr/share/doc/nvidia-dgx/runbooks/workloads/10-autonomous-agents-rag.md"
    test -x "$STAGE_DIR/usr/libexec/nvidia-dgx-menu"
    test -x "$STAGE_DIR/usr/share/ublue-os/user-setup.hooks.d/50-nvidia-dgx-menu.sh"
    test -f "$STAGE_DIR/usr/lib/systemd/user/nvidia-dgx-menu.service"
    test -L "$STAGE_DIR/usr/lib/systemd/user/graphical-session.target.wants/nvidia-dgx-menu.service"
    ;;
  openshell)
    echo "=== Smoke-testing OpenShell binaries ==="
    "$STAGE_DIR/usr/bin/openshell" --version
    "$STAGE_DIR/usr/bin/openshell-gateway" --version
    "$STAGE_DIR/usr/bin/openshell-prover" --version
    bash -n "$STAGE_DIR/usr/libexec/openshell/openshell-gateway-register"
    echo "=== Preflighting openshell-driver-podman ==="
    printf 'health_check_interval_secs = 10\n' | "$STAGE_DIR/usr/libexec/openshell/openshell-driver-podman" preflight

    echo "=== Checking OpenShell integration files ==="
    test -f "$STAGE_DIR/usr/lib/systemd/user/openshell-gateway.service"
    test -f "$STAGE_DIR/usr/lib/systemd/user-preset/80-openshell.preset"
    test -f "$STAGE_DIR/usr/share/openshell-gateway/gateway.toml.default"
    test -f "$STAGE_DIR/usr/share/licenses/openshell/LICENSE"
    test -f "$STAGE_DIR/usr/share/licenses/openshell/THIRD-PARTY-NOTICES"
    ;;
  *)
    echo "ERROR: Unknown sysext profile '$SYSEXT_NAME'" >&2
    exit 1
    ;;
esac

echo "Dakota ABI verification passed for ${SYSEXT_NAME}."
