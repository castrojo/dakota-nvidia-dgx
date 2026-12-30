---
title: Local AI & Coding Agents (llmman)
section: Hero Workloads
description: "Run local LLMs, coding agents (Claude Code, OpenCode, Codex, Hermes, OpenClaw), OpenAI- and Anthropic-compatible APIs, and Open WebUI on Project Bluefin using preinstalled llmman and rootless Podman."
order: 11
runme:
  version: v3
skipPrompts: true
---

# Local AI & Coding Agents (`llmman`)

**`llmman`** is preinstalled via `/usr/share/ublue-os/homebrew/preinstall.d/nvidia-dgx.Brewfile`. It exposes OpenAI- and Anthropic-compatible APIs on port **`17434`**.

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
PublishPort=127.0.0.1:3000:8080
Environment=OPENAI_API_BASE_URL=http://host.containers.internal:17434/v1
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

## Discover, Pull & Run Local Models

Use `llmman search` to see which models fit in your workstation's GPU memory (`FIT` column), then pull by short alias or Hugging Face repo (`hf.co/owner/repo`):

```bash {"name":"llmman-pull-run","tag":"llmman","excludeFromRunAll":"true","interactive":"true"}
# Check which Qwen3 models fit in your available VRAM
llmman search qwen3

# Pull by short alias (or pull directly from Hugging Face via hf.co/unsloth/Qwen3-8B-GGUF)
llmman pull qwen3.8

# Start an interactive chat session
llmman run qwen3.8
```

`llmman run` also supports multimodal generation flags such as `--video --seconds` when using compatible local video models (for example LTX).

## Launch Local Coding Agents (`llmman launch`)

`llmman launch` automatically starts a local inference backend, loads the requested model, and runs your coding agent CLI wired directly to your GPU with no cloud API key required:

```bash {"name":"llmman-launch-agent","tag":"llmman","excludeFromRunAll":"true","interactive":"true"}
# Launch Claude Code against a local model
llmman launch claude --model qwen3.8

# Other supported agents:
# llmman launch opencode --model qwen3.8
# llmman launch codex --model qwen3.8
# llmman launch hermes --model qwen3.8
# llmman launch openclaw --model qwen3.8
```

> **Tip**
>
> For sandboxed agents on rootless Podman, pair `llmman` with **OpenShell** — see [OpenShell Sandboxes](../05-openshell-sandboxes.md) and [Autonomous Agents & Private RAG](10-autonomous-agents-rag.md).

## Serve OpenAI- & Anthropic-Compatible APIs

`llmman serve` listens on `127.0.0.1:17434` by default and exposes OpenAI- and Anthropic-compatible APIs with automatic GPU detection, lazy loading, and idle unloading:

```bash {"name":"llmman-serve-api","tag":"llmman","excludeFromRunAll":"true","interactive":"false"}
llmman serve --host 127.0.0.1 --port 17434
```

Point any OpenAI-compatible coding agent CLI or editor extension at the local `llmman` endpoint:

```bash {"name":"llmman-coding-agent-env","tag":"llmman","excludeFromRunAll":"true","interactive":"false"}
export OPENAI_BASE_URL="http://127.0.0.1:17434/v1"
export OPENAI_API_KEY="local"
curl -sS "${OPENAI_BASE_URL}/models"
```

## Inspect Loaded Models & Token Usage

```bash {"name":"llmman-ps-usage","tag":"llmman","excludeFromRunAll":"true","interactive":"false"}
llmman ps
llmman usage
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
PublishPort=127.0.0.1:3000:8080
Environment=OPENAI_API_BASE_URL=http://host.containers.internal:17434/v1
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
- [Autonomous Agents & Private RAG](10-autonomous-agents-rag.md)
