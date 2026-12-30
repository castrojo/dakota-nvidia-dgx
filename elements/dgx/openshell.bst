# OpenShell v0.1.12 prebuilt x86_64 binaries.
# Pinned to v0.1.12 because it is the latest ai-openshell/openshell release
# shipping all 4 protocol-matched x86_64 Linux binaries including
# openshell-driver-podman. Starting in v0.1.13, desktop compute drivers moved
# to ai-openshell/desktop (no stable Linux release tarballs yet). Once
# ai-openshell/desktop publishes stable Linux releases, bump this element and
# add openshell-sandbox for sandbox_runtime_path.
kind: manual

(?):
- arch != 'x86_64':
    (!): OpenShell sysext requires x86_64

build-depends:
- core/sandbox-tools.bst
- freedesktop-sdk.bst:components/libarchive.bst
- freedesktop-sdk.bst:components/findutils.bst
- freedesktop-sdk.bst:bootstrap/binutils.bst

sources:
- kind: remote
  url: github-releases:ai-openshell/openshell/releases/download/v0.1.12/openshell-x86_64-unknown-linux-musl.tar.gz
  ref: c7a405a031cd2900d04a6489980a01653b6adac003b821dba0d5cc0e46240b5d
- kind: remote
  url: github-releases:ai-openshell/openshell/releases/download/v0.1.12/openshell-gateway-x86_64-unknown-linux-gnu.tar.gz
  ref: 7bc66d05fce1f374f5d1b3a03b85ffb3feeb89a90c3caec60fed597b7577b6b5
- kind: remote
  url: github-releases:ai-openshell/openshell/releases/download/v0.1.12/openshell-prover-x86_64-unknown-linux-musl.tar.gz
  ref: 4347d75c950208f1c6b180bee8f7c4e765d66a3afdc86fd17b2797d617cd5211
- kind: remote
  url: github-releases:ai-openshell/openshell/releases/download/v0.1.12/openshell-driver-podman-x86_64-unknown-linux-gnu.tar.gz
  ref: e962ca10ab26b733dbbee164295d65f454513e2b256a0695e31b01300a873766
- kind: remote
  url: github-raw:ai-openshell/openshell/v0.1.12/LICENSE
  ref: d07c0367e2861e7fe70fa1b679f879f4fa2f9138ade4457d44ecf8b2e135bb45
- kind: remote
  url: github-raw:ai-openshell/openshell/v0.1.12/THIRD-PARTY-NOTICES
  ref: 38553317c4658e42d36b5a59ec7a580a03efe830842eab84cefa2bf35234ac05

variables:
  strip-binaries: ''

config:
  install-commands:
  - |
    set -euo pipefail
    root='%{install-root}'
    mkdir -p "$root/usr/bin" "$root/usr/libexec/openshell" "$root/usr/share/licenses/openshell"

    extract_bin() {
      local archive="$1"
      local bin_name="$2"
      local dest="$3"
      local dir="unpack/$bin_name"
      mkdir -p "$dir"
      bsdtar --no-same-owner -xf "$archive" -C "$dir"
      local found
      found="$(find "$dir" -type f -name "$bin_name" -print -quit)"
      if [ -z "$found" ]; then
        echo "ERROR: $bin_name not found inside $archive" >&2
        exit 1
      fi
      install -Dm755 "$found" "$dest"
    }

    extract_bin openshell-x86_64-unknown-linux-musl.tar.gz openshell "$root/usr/bin/openshell"
    extract_bin openshell-gateway-x86_64-unknown-linux-gnu.tar.gz openshell-gateway "$root/usr/bin/openshell-gateway"
    extract_bin openshell-prover-x86_64-unknown-linux-musl.tar.gz openshell-prover "$root/usr/bin/openshell-prover"
    extract_bin openshell-driver-podman-x86_64-unknown-linux-gnu.tar.gz openshell-driver-podman "$root/usr/libexec/openshell/openshell-driver-podman"

    for f in \
      "$root/usr/bin/openshell" \
      "$root/usr/bin/openshell-gateway" \
      "$root/usr/bin/openshell-prover" \
      "$root/usr/libexec/openshell/openshell-driver-podman"
    do
      strip --strip-unneeded "$f" || true
    done

    install -Dm644 LICENSE "$root/usr/share/licenses/openshell/LICENSE"
    install -Dm644 THIRD-PARTY-NOTICES "$root/usr/share/licenses/openshell/THIRD-PARTY-NOTICES"
    chmod -R u=rwX,go=rX "$root/usr"
