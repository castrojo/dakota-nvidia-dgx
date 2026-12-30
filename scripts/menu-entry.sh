#!/usr/bin/env bash
# Add or remove the "NVidia Documentation" entry right under "Documentation"
# in the calling user's GNOME Custom Command Menu (dconf user layer).
# Runs without sudo so /etc/dconf/db/distro stays untouched across bootc upgrades.
set -euo pipefail

ACTION="${1:-}"
if [ "$ACTION" != "install" ] && [ "$ACTION" != "uninstall" ]; then
  echo "Usage: $0 install|uninstall" >&2
  exit 2
fi

DCONF_BASE="/org/gnome/shell/extensions/custom-command-list"
SCHEMA_ID="org.gnome.shell.extensions.custom-command-list"
SLOT=20
ENTRY="('NVidia Documentation', 'xdg-open /usr/share/doc/nvidia-dgx/index.html', '', true)"
DEFAULT_ORDER="[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]"

if ! command -v dconf >/dev/null 2>&1; then
  echo "NOTE: dconf not found; skipping command menu update. Run '$0 $ACTION' inside a GNOME session."
  exit 0
fi

if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ ! -S "/run/user/$(id -u)/bus" ]; then
  echo "NOTE: No desktop D-Bus session bus detected; skipping command menu update."
  echo "      Run '$0 $ACTION' from your desktop user session."
  exit 0
fi

if [ "$ACTION" = "install" ]; then
  CURRENT_ORDER="$(dconf read "$DCONF_BASE/command-order" 2>/dev/null || true)"
  if [ -z "$CURRENT_ORDER" ] && command -v gsettings >/dev/null 2>&1; then
    CURRENT_ORDER="$(gsettings get "$SCHEMA_ID" command-order 2>/dev/null || true)"
  fi
  if [ -z "$CURRENT_ORDER" ]; then
    CURRENT_ORDER="$DEFAULT_ORDER"
  fi

  NEW_ORDER="$(python3 -c '
import ast, sys
raw = sys.argv[1].strip()
slot = int(sys.argv[2])
try:
    order = [int(x) for x in ast.literal_eval(raw)]
except Exception:
    order = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
order = [x for x in order if x != slot]
if 10 in order:
    order.insert(order.index(10) + 1, slot)
elif 11 in order:
    order.insert(order.index(11), slot)
else:
    order.append(slot)
print("[" + ", ".join(str(x) for x in order) + "]")
' "$CURRENT_ORDER" "$SLOT")"

  EXISTING_ENTRY="$(dconf read "$DCONF_BASE/command${SLOT}" 2>/dev/null || true)"
  if [ "$EXISTING_ENTRY" = "$ENTRY" ] && [ "$NEW_ORDER" = "$CURRENT_ORDER" ]; then
    exit 0
  fi

  dconf write "$DCONF_BASE/command${SLOT}" "$ENTRY"
  dconf write "$DCONF_BASE/command-order" "$NEW_ORDER"
  echo "Added 'NVidia Documentation' (command${SLOT}) under 'Documentation' in the command menu."
else
  dconf reset "$DCONF_BASE/command${SLOT}"
  CURRENT_ORDER="$(dconf read "$DCONF_BASE/command-order" 2>/dev/null || true)"
  if [ -n "$CURRENT_ORDER" ]; then
    UPDATED_ORDER="$(python3 -c '
import ast, sys
raw = sys.argv[1].strip()
slot = int(sys.argv[2])
default_order = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
try:
    order = [int(x) for x in ast.literal_eval(raw)]
except Exception:
    print("RESET")
    sys.exit(0)
order = [x for x in order if x != slot]
if not order or order == default_order:
    print("RESET")
else:
    print("[" + ", ".join(str(x) for x in order) + "]")
' "$CURRENT_ORDER" "$SLOT")"

    if [ "$UPDATED_ORDER" = "RESET" ]; then
      dconf reset "$DCONF_BASE/command-order"
    else
      dconf write "$DCONF_BASE/command-order" "$UPDATED_ORDER"
    fi
  fi
  echo "Removed 'NVidia Documentation' (command${SLOT}) from the command menu."
fi
