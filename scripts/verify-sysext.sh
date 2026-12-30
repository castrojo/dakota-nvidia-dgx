#!/usr/bin/env bash
set -euo pipefail

RAW_IMAGE="${1:?Usage: verify-sysext.sh <path/to/sysext-*.raw> [verity.crt]}"
VERITY_CERT="${2:-}"

if [ ! -f "$RAW_IMAGE" ]; then
  echo "Image not found: $RAW_IMAGE" >&2
  exit 1
fi

echo "Validating DDI: $RAW_IMAGE"
systemd-dissect --validate "$RAW_IMAGE"

GPT_JSON="$(sfdisk -J "$RAW_IMAGE")"
if ! grep -qE '"name":\s*"root-' <<< "$GPT_JSON"; then
  echo "ERROR: Expected root partition in GPT table" >&2
  exit 1
fi
if ! grep -qE '"name":\s*"root-.*-verity"' <<< "$GPT_JSON"; then
  echo "ERROR: Expected root-*-verity partition in GPT table" >&2
  exit 1
fi
if [ -n "$VERITY_CERT" ]; then
  if ! grep -qE '"name":\s*"root-.*-verity-sig"' <<< "$GPT_JSON"; then
    echo "ERROR: Expected root-*-verity-sig partition in signed image" >&2
    exit 1
  fi
  if [ ! -f "$VERITY_CERT" ]; then
    echo "ERROR: Verity certificate not found: $VERITY_CERT" >&2
    exit 1
  fi
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

read -r SECTOR_SIZE ROOT_START ROOT_SIZE < <(
  python3 -c '
import json, re, sys
data = json.load(sys.stdin)["partitiontable"]
ss = data["sectorsize"]
for p in data["partitions"]:
    if re.match(r"^root-(?!.*-verity)", p.get("name", "")):
        print(ss, p["start"], p["size"])
        sys.exit(0)
sys.exit(1)
' <<< "$GPT_JSON"
)

dd if="$RAW_IMAGE" of="$TMP_DIR/root.erofs" bs="$SECTOR_SIZE" skip="$ROOT_START" count="$ROOT_SIZE" status=none
fsck.erofs --extract="$TMP_DIR/root" "$TMP_DIR/root.erofs" >/dev/null

LIST_OUT="$(cd "$TMP_DIR/root" && find . -mindepth 1 | sed 's|^\.||')"

for forbidden in \
  '^/usr/sbin(/|$)' \
  '^/etc(/|$)' \
  '^/usr/lib/os-release$' \
  '^/usr/share/glib-2\.0/schemas(/|$)'
do
  if grep -qE "$forbidden" <<< "$LIST_OUT"; then
    echo "ERROR: Image contains forbidden path matching '$forbidden'" >&2
    exit 1
  fi
done

# Auto-detect sysext profile from extension-release.<id>
EXT_REL=""
SYSEXT_NAME=""
for candidate in "$TMP_DIR/root/usr/lib/extension-release.d"/extension-release.*; do
  [ -f "$candidate" ] || continue
  EXT_REL="$candidate"
  SYSEXT_NAME="${candidate##*extension-release.}"
  break
done

if [ -z "$EXT_REL" ]; then
  echo "ERROR: Missing /usr/lib/extension-release.d/extension-release.* in $RAW_IMAGE" >&2
  exit 1
fi

case "$SYSEXT_NAME" in
  nvidia-dgx)
    REQUIRED_PATHS=(
      '^/usr/bin/nvcc$'
      '^/usr/bin/nvidia-ctk$'
      '^/usr/bin/nvidia-container-runtime$'
      '^/usr/bin/dcgmi$'
      '^/usr/bin/nv-hostengine$'
      '^/usr/bin/nvtop$'
      '^/usr/bin/lshw$'
      '^/usr/bin/nvidia-mig-parted$'
      '^/usr/bin/nvidia-dgx-status$'
      '^/usr/bin/tuned$'
      '^/usr/lib/x86_64-linux-gnu/libcudart\.so\.13$'
      '^/usr/lib/x86_64-linux-gnu/libcublas\.so\.13$'
      '^/usr/lib/x86_64-linux-gnu/libcudnn\.so\.9$'
      '^/usr/lib/x86_64-linux-gnu/libnccl\.so\.2$'
      '^/usr/lib/x86_64-linux-gnu/libdcgm\.so\.4$'
      '^/usr/lib/x86_64-linux-gnu/libnvidia-container\.so\.1$'
      '^/usr/lib/systemd/system/nvidia-dcgm\.service$'
      '^/usr/lib/systemd/system/tuned\.service$'
      '^/usr/lib/systemd/system-preset/80-nvidia-dgx\.preset$'
      '^/usr/lib/tmpfiles\.d/nvidia-dgx\.conf$'
      '^/usr/lib/udev/rules\.d/71-nvidia-ctk\.rules$'
      '^/usr/lib/environment\.d/60-cuda\.conf$'
      '^/usr/share/nvidia-dgx/etc/profile\.d/cuda\.sh$'
      '^/usr/share/nvidia-dgx/quadlets/dcgm-exporter\.container$'
      '^/usr/share/ublue-os/homebrew/preinstall\.d/nvidia-dgx\.Brewfile$'
      '^/usr/share/doc/nvidia-dgx/index\.html$'
      '^/usr/share/doc/nvidia-dgx/runbooks/01-overview\.md$'
      '^/usr/share/doc/nvidia-dgx/runbooks/05-openshell-sandboxes\.md$'
      '^/usr/share/doc/nvidia-dgx/runbooks/workloads/00-workload-catalog\.md$'
      '^/usr/share/doc/nvidia-dgx/runbooks/workloads/10-autonomous-agents-rag\.md$'
      '^/usr/libexec/nvidia-dgx-menu$'
      '^/usr/share/ublue-os/user-setup\.hooks\.d/50-nvidia-dgx-menu\.sh$'
      '^/usr/lib/systemd/user/nvidia-dgx-menu\.service$'
      '^/usr/lib/systemd/user/graphical-session\.target\.wants/nvidia-dgx-menu\.service$'
      '^/usr/lib/extension-release\.d/extension-release\.nvidia-dgx$'
    )
    ;;
  openshell)
    REQUIRED_PATHS=(
      '^/usr/bin/openshell$'
      '^/usr/bin/openshell-gateway$'
      '^/usr/bin/openshell-prover$'
      '^/usr/libexec/openshell/openshell-driver-podman$'
      '^/usr/libexec/openshell/openshell-gateway-register$'
      '^/usr/lib/systemd/user/openshell-gateway\.service$'
      '^/usr/lib/systemd/user-preset/80-openshell\.preset$'
      '^/usr/share/openshell-gateway/gateway\.toml\.default$'
      '^/usr/share/licenses/openshell/LICENSE$'
      '^/usr/share/licenses/openshell/THIRD-PARTY-NOTICES$'
      '^/usr/lib/extension-release\.d/extension-release\.openshell$'
    )
    ;;
  *)
    echo "ERROR: Unknown sysext profile '$SYSEXT_NAME' in $RAW_IMAGE" >&2
    exit 1
    ;;
esac

for required in "${REQUIRED_PATHS[@]}"; do
  if ! grep -qE "$required" <<< "$LIST_OUT"; then
    echo "ERROR: Missing expected path matching '$required' in $RAW_IMAGE" >&2
    exit 1
  fi
done

for forbidden_key in '^IMAGE_ID=' '^IMAGE_VERSION='; do
  if grep -qE "$forbidden_key" "$EXT_REL"; then
    echo "ERROR: extension-release.${SYSEXT_NAME} must not contain '$forbidden_key' (matches host os-release)" >&2
    exit 1
  fi
done
for key in \
  '^SYSEXT_SCOPE=system$' \
  '^EXTENSION_RELOAD_MANAGER=1$' \
  "^SYSEXT_ID=${SYSEXT_NAME}$" \
  '^SYSEXT_VERSION_ID=' \
  '^ARCHITECTURE='
do
  if ! grep -qE "$key" "$EXT_REL"; then
    echo "ERROR: extension-release.${SYSEXT_NAME} missing '$key'" >&2
    exit 1
  fi
done

if [ -n "$VERITY_CERT" ]; then
  read -r VERITY_START _ < <(
    python3 -c '
import json, re, sys
data = json.load(sys.stdin)["partitiontable"]
for p in data["partitions"]:
    if re.match(r"^root-.*-verity$", p.get("name", "")):
        print(p["start"], p["size"])
        sys.exit(0)
sys.exit(1)
' <<< "$GPT_JSON"
  )
  read -r SIG_START SIG_SIZE < <(
    python3 -c '
import json, re, sys
data = json.load(sys.stdin)["partitiontable"]
for p in data["partitions"]:
    if re.match(r"^root-.*-verity-sig$", p.get("name", "")):
        print(p["start"], p["size"])
        sys.exit(0)
sys.exit(1)
' <<< "$GPT_JSON"
  )
  dd if="$RAW_IMAGE" of="$TMP_DIR/sig.raw" bs="$SECTOR_SIZE" skip="$SIG_START" count="$SIG_SIZE" status=none
  python3 -c '
import base64, json, sys
raw = open(sys.argv[1], "rb").read().rstrip(b"\x00")
obj = json.loads(raw)
open(sys.argv[2], "wb").write(base64.b64decode(obj["signature"], validate=True))
open(sys.argv[3], "wb").write(obj["rootHash"].encode("ascii"))
' "$TMP_DIR/sig.raw" "$TMP_DIR/sig.der" "$TMP_DIR/roothash.txt"
  if ! openssl cms -verify -binary -inform DER -in "$TMP_DIR/sig.der" \
      -nointern -certfile "$VERITY_CERT" -CAfile "$VERITY_CERT" \
      -no-CApath -no-CAstore -purpose any \
      -content "$TMP_DIR/roothash.txt" -out /dev/null 2>/dev/null; then
    echo "ERROR: dm-verity CMS signature verification failed against $VERITY_CERT" >&2
    exit 1
  fi
  if command -v veritysetup >/dev/null 2>&1; then
    HASH_OFFSET=$((VERITY_START * SECTOR_SIZE))
    ROOT_HASH="$(cat "$TMP_DIR/roothash.txt")"
    veritysetup verify --hash-offset="$HASH_OFFSET" "$TMP_DIR/root.erofs" "$RAW_IMAGE" "$ROOT_HASH"
  fi
fi

echo "All ${SYSEXT_NAME} sysext layout and verity checks passed."
