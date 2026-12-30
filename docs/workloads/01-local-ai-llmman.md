---
title: Local AI & Coding Agents (llmman)
section: Hero Workloads
description: Run local LLMs, OpenAI-compatible APIs, coding agents, and Open WebUI on Project Bluefin using preinstalled llmman and rootless Podman.
order: 11
runme:
  version: v3
skipPrompts: true
---

# Local AI & Coding Agents (`llmman`)

**`llmman`** is Project Bluefin's official local LLM recommendation. The `nvidia-dgx` sysext preinstalls `llmman` automatically via `/usr/share/ublue-os/homebrew/preinstall.d/nvidia-dgx.Brewfile` with no logout required.

## Verify Container Manifests & Brewfile (CI)

```bash {"name":"llmman-ci-check","tag":"ci,llmman","interactive":"false"}
bf=""
for candidate in \
  "${REPO_ROOT:-}/files/nvidia-dgx/nvidia-dgx.Brewfile" \
  "files/nvidia-dgx/nvidia-dgx.Brewfile" \
  "../files/nvidia-dgx/nvidia-dgx.Brewfile" \
  "../../files/nvidia-dgx/nvidia-dgx.Brewfile" \
  "/usr/share/ublue-os/homebrew/preinstall.d/nvidia-dgx.Brewfile"; do
  if [ -n "$candidate" ] && [ -f "$candidate" ]; then
    bf="$candidate"
    break
  fi
done
test -n "$bf" || { echo "ERROR: nvidia-dgx.Brewfile not found" >&2; exit 1; }
grep -q 'llmman' "$bf"
skopeo inspect --raw docker://ghcr.io/open-webui/open-webui:main >/dev/null
echo "Verified llmman Brewfile ($bf) and ghcr.io/open-webui/open-webui:main"
```

Verify the Open WebUI Podman Quadlet syntax cleanly:

```bash {"name":"llmman-quadlet-dryrun","tag":"ci,llmman","interactive":"false"}
if [ ! -x /usr/libexec/podman/quadlet ]; then
  echo "quadlet binary not present; skipping dryrun"
  exit 0
fi
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/open-webui.container" <<'EOF'
[Unit]
Description=Open WebUI for Local LLMs
After=network-online.target

[Container]
Image=ghcr.io/open-webui/open-webui:main
PublishPort=3000:8080
Environment=OPENAI_API_BASE_URL=http://host.containers.internal:11434/v1
Environment=WEBUI_AUTH=false
Volume=open-webui:/app/backend/data

[Service]
Restart=on-failure

[Install]
WantedBy=default.target
EOF
XDG_CONFIG_HOME="$tmp" QUADLET_UNIT_DIRS="$tmp" /usr/libexec/podman/quadlet --user --dryrun >/dev/null
echo "Open WebUI Quadlet dry-run OK"
```

## Verify `llmman` Installation

```bash {"name":"llmman-sysext-smoke","tag":"sysext-smoke,llmman","interactive":"false"}
if ! command -v llmman >/dev/null 2>&1; then
  echo "llmman not installed yet — run: brew install llmmanorg/tap/llmman" >&2
  exit 1
fi
llmman --version
```

## Single-GPU Runtime Check

```bash {"name":"llmman-gpu-smoke","tag":"gpu-smoke,llmman","interactive":"false"}
nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader
command -v llmman >/dev/null
llmman --help | head -n 20
```

## Manual Install (If Needed)

If you want to install `llmman` standalone on another Project Bluefin machine:

```bash {"name":"llmman-brew-install","tag":"llmman","excludeFromRunAll":"true","interactive":"false"}
brew install llmmanorg/tap/llmman
```

## Pull, Chat, Serve & Launch Coding Agents

```bash {"name":"llmman-pull-run","tag":"llmman","excludeFromRunAll":"true","interactive":"true"}
# Pull a compact GGUF model sized for 8-12 GB VRAM
llmman pull hf://unsloth/Qwen3-8B-GGUF:Q4_K_M

# Start an interactive chat session
llmman run Qwen3-8B
```

Serve a local OpenAI-compatible API endpoint for editors and CLI coding agents:

```bash {"name":"llmman-serve-api","tag":"llmman","excludeFromRunAll":"true","interactive":"false"}
llmman serve --host 127.0.0.1 --port 11434
```

### Connecting Coding Agents

Point any OpenAI-compatible coding agent CLI or editor extension at the local `llmman` endpoint (no cloud API key required):

```bash {"name":"llmman-coding-agent-env","tag":"llmman","excludeFromRunAll":"true","interactive":"false"}
export OPENAI_BASE_URL="http://127.0.0.1:11434/v1"
export OPENAI_API_KEY="local"
curl -sS "${OPENAI_BASE_URL}/models"
```

## Deploy Open WebUI as a Podman Quadlet

```bash {"name":"llmman-install-open-webui","tag":"llmman","excludeFromRunAll":"true","interactive":"false"}
mkdir -p ~/.config/containers/systemd
cat > ~/.config/containers/systemd/open-webui.container <<'EOF'
[Unit]
Description=Open WebUI for Local LLMs
After=network-online.target

[Container]
Image=ghcr.io/open-webui/open-webui:main
PublishPort=3000:8080
Environment=OPENAI_API_BASE_URL=http://host.containers.internal:11434/v1
Environment=WEBUI_AUTH=false
Volume=open-webui:/app/backend/data

[Service]
Restart=on-failure

[Install]
WantedBy=default.target
EOF
systemctl --user daemon-reload
systemctl --user enable --now open-webui.service
echo "Open WebUI available at http://127.0.0.1:3000"
```

## Further Reading

- [llmman Project Repository](https://github.com/llmmanorg/llmman)
- [Open WebUI Documentation](https://docs.openwebui.com/)
- [NVIDIA DGX Playbooks](https://github.com/NVIDIA/dgx-spark-playbooks)
