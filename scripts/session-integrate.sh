#!/usr/bin/env bash
# Integrate (or remove) the NVIDIA DGX stack in the calling user's live desktop
# session without requiring logout/relogin:
#   - applies/clears CUDA & Homebrew env vars in systemd --user / D-Bus
#   - triggers brew-preinstall immediately so llmman installs/reconciles now
#   - adds/removes "NVidia Documentation" in the GNOME Custom Command Menu
set -euo pipefail

ACTION="${1:-}"
if [ "$ACTION" != "install" ] && [ "$ACTION" != "uninstall" ]; then
  echo "Usage: $0 install|uninstall" >&2
  exit 2
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BREWFILE="/usr/share/ublue-os/homebrew/preinstall.d/nvidia-dgx.Brewfile"
BREW_BIN="/home/linuxbrew/.linuxbrew/bin/brew"

if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ ! -S "/run/user/$(id -u)/bus" ]; then
  echo "NOTE: No desktop D-Bus session bus detected; skipping live session integration."
  echo "      Run '$0 $ACTION' from your desktop user session."
  exit 0
fi

get_user_env() {
  local key="$1"
  systemctl --user show-environment 2>/dev/null | awk -F= -v k="$key" '$1 == k { sub(/^[^=]*=/, ""); print; exit }' || true
}

run_brew_preinstall() {
  if systemctl --user cat brew-preinstall.service >/dev/null 2>&1; then
    echo "Running brew-preinstall.service..."
    systemctl --user start brew-preinstall.service || \
      echo "NOTE: brew-preinstall.service will retry automatically (check: journalctl --user -u brew-preinstall.service)."
  elif [ -x /usr/libexec/brew-preinstall ]; then
    echo "Running /usr/libexec/brew-preinstall..."
    /usr/libexec/brew-preinstall || \
      echo "NOTE: brew-preinstall exited non-zero; retry later or run 'brew install llmmanorg/tap/llmman'."
  elif [ "$ACTION" = "install" ] && [ -x "$BREW_BIN" ] && [ -f "$BREWFILE" ]; then
    echo "Installing llmman from $BREWFILE..."
    (
      "$BREW_BIN" tap llmmanorg/tap &&
      "$BREW_BIN" trust llmmanorg/tap &&
      "$BREW_BIN" bundle --file="$BREWFILE"
    ) || echo "NOTE: brew bundle exited non-zero; run 'brew install llmmanorg/tap/llmman' to retry."
  else
    echo "NOTE: brew-preinstall not available; skipping automatic llmman reconciliation."
  fi
}

update_env_list() {
  local mode="$1"
  local current="$2"
  shift 2
  python3 -c '
import sys
mode = sys.argv[1]
raw = sys.argv[2]
targets = sys.argv[3:]
parts = [p for p in raw.split(":") if p]
if mode == "add":
    for t in reversed(targets):
        if t and t not in parts:
            parts.insert(0, t)
elif mode == "remove":
    parts = [p for p in parts if p not in targets]
print(":".join(parts))
' "$mode" "$current" "$@"
}

if [ "$ACTION" = "install" ]; then
  # 1. Push CUDA & Homebrew env into the live user session (no relogin required)
  cur_path="$(get_user_env PATH)"
  [ -n "$cur_path" ] || cur_path="/usr/local/bin:/usr/bin:/bin"
  add_paths=("/usr/lib/cuda/bin")
  if [ -d /home/linuxbrew/.linuxbrew/bin ]; then
    add_paths+=("/home/linuxbrew/.linuxbrew/bin")
  fi
  new_path="$(update_env_list add "$cur_path" "${add_paths[@]}")"

  cur_pkgcfg="$(get_user_env PKG_CONFIG_PATH)"
  new_pkgcfg="$(update_env_list add "$cur_pkgcfg" "/usr/lib/cuda/pkg-config")"

  systemctl --user set-environment \
    CUDA_HOME=/usr/lib/cuda \
    CUDA_PATH=/usr/lib/cuda \
    CUDAToolkit_ROOT=/usr/lib/cuda \
    "PATH=$new_path" \
    "PKG_CONFIG_PATH=$new_pkgcfg" 2>/dev/null || true

  if command -v dbus-update-activation-environment >/dev/null 2>&1; then
    dbus-update-activation-environment --systemd \
      CUDA_HOME=/usr/lib/cuda \
      CUDA_PATH=/usr/lib/cuda \
      CUDAToolkit_ROOT=/usr/lib/cuda \
      "PATH=$new_path" \
      "PKG_CONFIG_PATH=$new_pkgcfg" 2>/dev/null || true
  fi
  echo "Applied CUDA and Homebrew environment variables to the live session (no relogin needed)."

  # 2. Trigger brew-preinstall immediately so llmman installs right away
  run_brew_preinstall

  # 3. Wire "NVidia Documentation" into the GNOME command menu
  "$SCRIPT_DIR/menu-entry.sh" install
else
  # 1. Remove "NVidia Documentation" from the GNOME command menu
  "$SCRIPT_DIR/menu-entry.sh" uninstall

  # 2. Reconcile brew-preinstall (must run after systemd-sysext unmerge)
  run_brew_preinstall

  # 3. Remove CUDA env vars from the live user session
  systemctl --user unset-environment CUDA_HOME CUDA_PATH CUDAToolkit_ROOT 2>/dev/null || true

  cur_path="$(get_user_env PATH)"
  if [ -n "$cur_path" ]; then
    new_path="$(update_env_list remove "$cur_path" "/usr/lib/cuda/bin")"
    systemctl --user set-environment "PATH=$new_path" 2>/dev/null || true
    if command -v dbus-update-activation-environment >/dev/null 2>&1; then
      dbus-update-activation-environment --systemd "PATH=$new_path" 2>/dev/null || true
    fi
  fi

  cur_pkgcfg="$(get_user_env PKG_CONFIG_PATH)"
  if [ -n "$cur_pkgcfg" ]; then
    new_pkgcfg="$(update_env_list remove "$cur_pkgcfg" "/usr/lib/cuda/pkg-config")"
    if [ -n "$new_pkgcfg" ]; then
      systemctl --user set-environment "PKG_CONFIG_PATH=$new_pkgcfg" 2>/dev/null || true
      if command -v dbus-update-activation-environment >/dev/null 2>&1; then
        dbus-update-activation-environment --systemd "PKG_CONFIG_PATH=$new_pkgcfg" 2>/dev/null || true
      fi
    else
      systemctl --user unset-environment PKG_CONFIG_PATH 2>/dev/null || true
    fi
  fi
  echo "Cleared CUDA environment variables from the live session."
fi
