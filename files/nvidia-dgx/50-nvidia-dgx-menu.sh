#!/usr/bin/env bash
# Ensure "NVidia Documentation" (slot 20) is registered in the user's
# GNOME Custom Command Menu when the nvidia-dgx sysext is merged.
set -euo pipefail
if [ -x /usr/libexec/nvidia-dgx-menu ] && [ -r /usr/share/doc/nvidia-dgx/index.html ]; then
  /usr/libexec/nvidia-dgx-menu install
fi
