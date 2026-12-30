#!/usr/bin/env bash
set -euo pipefail

RUNME_VERSION="v3.17.8"
RUNME_SHA256="0818929210e2c46e17770f8bffde7538e3f8a5ef379b19a2893a242afc8a6d66"
INSTALL_DIR="${INSTALL_DIR:-/usr/local/bin}"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

curl -fsSL -o "$tmp/runme.tar.gz" \
  "https://github.com/runmedev/runme/releases/download/${RUNME_VERSION}/runme_linux_x86_64.tar.gz"
echo "${RUNME_SHA256}  ${tmp}/runme.tar.gz" | sha256sum -c -
tar -xzf "$tmp/runme.tar.gz" -C "$tmp" runme

if [ -w "$INSTALL_DIR" ] || [ "$(id -u)" -eq 0 ]; then
  install -m 0755 "$tmp/runme" "$INSTALL_DIR/runme"
else
  sudo install -m 0755 "$tmp/runme" "$INSTALL_DIR/runme"
fi

"$INSTALL_DIR/runme" --version
