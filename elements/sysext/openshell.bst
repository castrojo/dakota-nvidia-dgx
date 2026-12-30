# Standalone companion systemd-sysext for OpenShell:
# openshell CLI, openshell-gateway, openshell-prover, openshell-driver-podman,
# systemd user unit, default rootless Podman config, and licenses.
# Zero /etc, /usr/sbin, /usr/lib/os-release, or gschemas.
kind: manual

sources:
- kind: local
  path: files/openshell
  directory: openshell-files

(?):
- arch != 'x86_64':
    (!): OpenShell sysext requires x86_64

build-depends:
- core/sandbox-tools.bst
- dgx/openshell.bst

variables:
  (@): include/sysext-variables.yml
  strip-binaries: ''
  extension: openshell
  extension-version: '2026.12.30'
  sysext-id-field: '_any'
  (?):
  - sysext_catalog_mode:
      sysext-id-field: '%{sysext-os-id}'

config:
  install-commands:
  - |
    set -euo pipefail
    root='%{install-root}'
    usr="$root/usr"
    lib="$usr/lib"
    licenses="$usr/share/licenses/%{extension}"
    mkdir -p "$usr/bin" "$usr/libexec/openshell" "$lib/systemd/user" \
      "$lib/systemd/user-preset" "$lib/extension-release.d" \
      "$usr/share/openshell-gateway" "$licenses"

    install -Dm755 -t "$usr/bin" \
      /usr/bin/openshell \
      /usr/bin/openshell-gateway \
      /usr/bin/openshell-prover
    install -Dm755 /usr/libexec/openshell/openshell-driver-podman \
      "$usr/libexec/openshell/openshell-driver-podman"
    install -Dm755 openshell-files/openshell-gateway-register \
      "$usr/libexec/openshell/openshell-gateway-register"

    install -Dm644 openshell-files/openshell-gateway.service \
      "$lib/systemd/user/openshell-gateway.service"
    install -Dm644 openshell-files/80-openshell.preset \
      "$lib/systemd/user-preset/80-openshell.preset"
    install -Dm644 openshell-files/gateway.toml.default \
      "$usr/share/openshell-gateway/gateway.toml.default"

    cp -a /usr/share/licenses/openshell/. "$licenses/"

    # extension-release metadata (no IMAGE_ID/IMAGE_VERSION — those match the HOST os-release)
    cat >"$lib/extension-release.d/extension-release.%{extension}" <<EOF
    ID=%{sysext-id-field}
    ARCHITECTURE=%{sysext-arch}
    SYSEXT_SCOPE=system
    SYSEXT_ID=%{extension}
    SYSEXT_VERSION_ID=%{extension-version}
    EXTENSION_RELOAD_MANAGER=1
    EOF
    if [ '%{sysext-id-field}' != '_any' ]; then
      echo "SYSEXT_LEVEL=%{sysext-level}" >>"$lib/extension-release.d/extension-release.%{extension}"
    fi

    # Safety invariants: never shadow /usr/sbin, /usr/lib/os-release, /etc, or host gschemas
    for forbidden in \
      "$root/etc" \
      "$usr/sbin" \
      "$usr/lib/os-release" \
      "$usr/share/glib-2.0/schemas"
    do
      if [ -e "$forbidden" ]; then
        echo "ERROR: Forbidden path in sysext tree: $forbidden" >&2
        exit 1
      fi
    done

    chmod -R u=rwX,go=rX "$usr"
