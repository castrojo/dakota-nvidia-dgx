---
title: OpenShell Sandboxes
section: Overview & Platform
description: "Autonomous AI agent sandboxing with OpenShell using rootless Podman, CDI GPUs, and Cedar policies."
order: 5
runme:
  version: v3
skipPrompts: true
---

# OpenShell Sandboxes

[**OpenShell**](https://github.com/ai-openshell/openshell) is a [CNCF](https://www.cncf.io/) Sandbox project packaged as a signed `systemd-sysext` (`openshell`, `component:openshell`) updated independently via `updatectl`. It runs autonomous AI agents on rootless **Podman** with **CDI** GPU passthrough, **Prometheus** metrics compatibility, and optional **OpenTelemetry** tracing.

## Architecture

Each sandbox runs two rootless Podman containers:

1. **Workload container** — `network=none`, Landlock filesystem restrictions, seccomp syscall mediation; never sees upstream credentials.
2. **Supervisor container** — holds sandbox-scoped gateway credentials, evaluates **Cedar** policies, and proxies approved egress over a private Unix socket.

| Component | Path | Version |
| --- | --- | --- |
| `openshell` | `/usr/bin/openshell` | `v0.1.12` |
| `openshell-gateway` | `/usr/bin/openshell-gateway` | `v0.1.12` |
| `openshell-prover` | `/usr/bin/openshell-prover` | `v0.1.12` |
| `openshell-driver-podman` | `/usr/libexec/openshell/openshell-driver-podman` | `v0.1.12` |
| `openshell-gateway-register` | `/usr/libexec/openshell/openshell-gateway-register` | `VERSION` |
| `openshell-gateway.service` | `/usr/lib/systemd/user/openshell-gateway.service` | `VERSION` |
| `gateway.toml.default` | `/usr/share/openshell-gateway/gateway.toml.default` | `VERSION` |

## Verify Packaging & Runtime

```bash {"name":"openshell-ci-check","tag":"ci,openshell","interactive":"false"}
cfg=""
for candidate in \
  "${REPO_ROOT:-}/files/openshell/gateway.toml.default" \
  "files/openshell/gateway.toml.default" \
  "../files/openshell/gateway.toml.default" \
  "/usr/share/openshell-gateway/gateway.toml.default"; do
  if [ -n "$candidate" ] && [ -f "$candidate" ]; then
    cfg="$candidate"
    break
  fi
done
test -n "$cfg" || { echo "ERROR: gateway.toml.default not found" >&2; exit 1; }
grep -q '^version = 2$' "$cfg"
grep -q '^compute_driver = "podman"$' "$cfg"
grep -q '^health_check_interval_secs = 10$' "$cfg"
echo "Verified default gateway config: $cfg"

unit=""
for candidate in \
  "${REPO_ROOT:-}/files/openshell/openshell-gateway.service" \
  "files/openshell/openshell-gateway.service" \
  "../files/openshell/openshell-gateway.service" \
  "/usr/lib/systemd/user/openshell-gateway.service"; do
  if [ -n "$candidate" ] && [ -f "$candidate" ]; then
    unit="$candidate"
    break
  fi
done
test -n "$unit" || { echo "ERROR: openshell-gateway.service not found" >&2; exit 1; }
grep -q '^Wants=podman.socket$' "$unit"
grep -q '^ConditionPathExists=/usr/bin/openshell-gateway$' "$unit"
echo "Verified user service unit: $unit"

if [ -n "${REPO_ROOT:-}" ] && [ -f "${REPO_ROOT}/sysupdate.openshell.component" ]; then
  grep -q 'openshell-@v-%a.raw.zst' "${REPO_ROOT}/sysupdate.openshell.d/50-openshell.transfer"
  echo "Verified sysupdate.openshell metadata"
fi
```

```bash {"name":"openshell-sysext-smoke","tag":"sysext-smoke,openshell","interactive":"false"}
for cmd in openshell openshell-gateway openshell-prover; do
  command -v "$cmd" >/dev/null || { echo "MISSING: $cmd" >&2; exit 1; }
  "$cmd" --version
done
test -x /usr/libexec/openshell/openshell-driver-podman
systemctl --user is-active podman.socket
systemctl --user is-active openshell-gateway.service
openshell status
```

## GPU Passthrough (CDI)

On first start, `openshell-gateway.service` seeds `~/.config/openshell/gateway.toml` with default rootless Podman settings (`compute_driver = "podman"`, `health_check_interval_secs = 10`, `allow_driver_config = false`). `--gpu` auto-selects devices from `/var/run/cdi/nvidia.yaml` round-robin.

```bash {"name":"openshell-gpu-smoke","tag":"gpu-smoke,openshell","interactive":"false"}
nvidia-ctk cdi list
openshell status
```

```bash {"name":"openshell-sandbox-gpu-example","tag":"openshell","excludeFromRunAll":"true","interactive":"true"}
openshell sandbox create --gpu -- claude
```

To pin a specific GPU via `--driver-config-json '{"podman":{"cdi_devices":["nvidia.com/gpu=0"]}}'`, add `allow_driver_config = true` under `[openshell.gateway]` in `~/.config/openshell/gateway.toml` and run `systemctl --user restart openshell-gateway.service`.

## Policy Prover (`openshell-prover`)

```bash {"name":"openshell-prover-check","tag":"openshell","excludeFromRunAll":"true","interactive":"false"}
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/boundary.yaml" <<'EOF'
version: 1
filesystem_policy:
  read_only:
    - /usr
EOF
cat > "$tmp/candidate.yaml" <<'EOF'
version: 1
filesystem_policy:
  read_only:
    - /usr
  read_write:
    - /tmp
EOF
openshell-prover check "$tmp/candidate.yaml" --boundary "$tmp/boundary.yaml" || true
```

## Local Inference Provider (`llmman`)

Register the local `llmman` endpoint (`http://127.0.0.1:17434/v1` — see [Local AI & Coding Agents](workloads/01-local-ai-llmman.md)) as an OpenShell provider:

```bash {"name":"openshell-attach-llmman","tag":"openshell","excludeFromRunAll":"true","interactive":"false"}
openshell provider create --name llmman --type openai \
  --credential OPENAI_BASE_URL=http://127.0.0.1:17434/v1 \
  --credential OPENAI_API_KEY=local
openshell provider list
```

## Gateway Operations

```bash {"name":"openshell-gateway-ops","tag":"openshell","excludeFromRunAll":"true","interactive":"false"}
systemctl --user status openshell-gateway.service --no-pager
journalctl --user -u openshell-gateway.service -n 50 --no-pager
```

- **Persist across logout:** `sudo loginctl enable-linger "$USER"`.
- **Multi-user hosts:** `openshell-gateway.service` defaults to `127.0.0.1:17670` and is enabled by preset. Secondary users should run `systemctl --user disable --now openshell-gateway.service` or override `bind_address` in `~/.config/openshell/gateway.toml`.
- **Independent lifecycle:** `sudo updatectl update component:openshell`, `just install-openshell`, `just uninstall-openshell`.

## Further Reading

- [OpenShell Repository](https://github.com/ai-openshell/openshell)
- [OpenShell Documentation](https://docs.nvidia.com/openshell/latest/)
- [Autonomous Agents & Private RAG](workloads/10-autonomous-agents-rag.md)
