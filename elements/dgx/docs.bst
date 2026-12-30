# Self-contained offline HTML documentation and Runme runbooks built from docs/.
kind: manual

sources:
- kind: local
  path: docs
  directory: docs
- kind: local
  path: scripts/build-docs.py
- kind: local
  path: VERSION

build-depends:
- core/sandbox-tools.bst
- freedesktop-sdk.bst:components/python3.bst

variables:
  strip-binaries: ''

config:
  install-commands:
  - |
    set -euo pipefail
    python3 build-docs.py \
      --docs-dir docs \
      --version "$(tr -d '[:space:]' < VERSION)" \
      --output "%{install-root}/usr/share/doc/nvidia-dgx/index.html"
    chmod 0644 "%{install-root}/usr/share/doc/nvidia-dgx/index.html"
    install -d -m 0755 "%{install-root}/usr/share/doc/nvidia-dgx/runbooks/workloads"
    install -m 0644 docs/*.md "%{install-root}/usr/share/doc/nvidia-dgx/runbooks/"
    install -m 0644 docs/workloads/*.md "%{install-root}/usr/share/doc/nvidia-dgx/runbooks/workloads/"
