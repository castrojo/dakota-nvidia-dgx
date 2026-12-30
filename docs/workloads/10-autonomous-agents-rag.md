---
title: Autonomous Agents & Private RAG
section: Hero Workloads
description: "Run sandboxed AI agents with OpenShell and NemoClaw on rootless Podman alongside private GPU document parsing (Docling) and Qdrant RAG."
order: 20
runme:
  version: v3
skipPrompts: true
---

# Autonomous Agents & Private RAG

Run autonomous coding and workflow agents inside [**OpenShell**](https://github.com/ai-openshell/openshell) / **NemoClaw** default-deny sandboxes backed by rootless **Podman**, and power private local Retrieval-Augmented Generation (RAG) with GPU-accelerated **Docling Serve** and **Qdrant**.

## Verify Container Manifests & Quadlet Syntax (CI)

```bash {"name":"agents-rag-ci-manifests","tag":"ci,agents-rag","interactive":"false"}
for img in \
  quay.io/docling-project/docling-serve-cu128:latest \
  docker.io/qdrant/qdrant:latest; do
  skopeo inspect --raw "docker://${img}" >/dev/null
  echo "OK: ${img}"
done
```

Validate both the Docling Serve and Qdrant Podman Quadlet units:

```bash {"name":"agents-rag-quadlet-dryrun","tag":"ci,agents-rag","interactive":"false"}
if [ ! -x /usr/libexec/podman/quadlet ]; then
  echo "quadlet binary not present; skipping dryrun"
  exit 0
fi
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/docling-serve.container" <<'EOF'
[Unit]
Description=Docling Serve GPU Document Parsing API
After=network-online.target

[Container]
Image=quay.io/docling-project/docling-serve-cu128:latest
AddDevice=nvidia.com/gpu=all
PublishPort=127.0.0.1:5001:5001
Environment=DOCLING_SERVE_ENABLE_UI=1

[Service]
Restart=on-failure

[Install]
WantedBy=default.target
EOF
cat > "$tmp/qdrant.container" <<'EOF'
[Unit]
Description=Qdrant Local Vector Database
After=network-online.target

[Container]
Image=docker.io/qdrant/qdrant:latest
PublishPort=127.0.0.1:6333:6333
Volume=qdrant-storage:/qdrant/storage

[Service]
Restart=on-failure

[Install]
WantedBy=default.target
EOF
XDG_CONFIG_HOME="$tmp" QUADLET_UNIT_DIRS="$tmp" /usr/libexec/podman/quadlet --user --dryrun >/dev/null
echo "Docling Serve + Qdrant Quadlet dry-run OK"
```

## Single-GPU Readiness Check

```bash {"name":"agents-rag-gpu-smoke","tag":"gpu-smoke,agents-rag","interactive":"false"}
podman run --rm --device nvidia.com/gpu=all \
  nvcr.io/nvidia/cuda:13.5.1-base-ubuntu26.04 \
  nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader
systemctl --user status podman.socket --no-pager || true
```

## Sandboxed Agents with OpenShell & NemoClaw

**OpenShell** ships as the `openshell` companion sysext alongside `nvidia-dgx`. See [OpenShell Sandboxes](../05-openshell-sandboxes.md) for architecture, CDI GPU passthrough, Cedar policy proving, and gateway operations.

Verify your preinstalled OpenShell gateway and Podman socket are healthy:

```bash {"name":"agents-openshell-verify","tag":"agents-rag","excludeFromRunAll":"true","interactive":"false"}
systemctl --user status podman.socket openshell-gateway.service --no-pager
openshell status
```

> **Tip**
>
> **Fully local inference routing:** Route NemoClaw / OpenClaw / Hermes agents to your local `llmman` endpoint (`http://127.0.0.1:17434/v1` — see [Local AI & Coding Agents](01-local-ai-llmman.md)) or `vLLM` (`http://127.0.0.1:8000/v1` — see [LLM Serving](02-llm-serving-vllm-nim.md)) so sensitive code and documents never leave your workstation.

## Private RAG: GPU Document Parsing (`Docling Serve`) & Vector Store (`Qdrant`)

**Docling Serve** converts complex PDFs, scanned invoices, and multi-column tables into clean Markdown/JSON on your GPU (with a built-in web UI at `/ui`), and **Qdrant** stores embeddings locally for fast semantic retrieval:

```bash {"name":"agents-rag-install-quadlets","tag":"agents-rag","excludeFromRunAll":"true","interactive":"false"}
mkdir -p "$HOME/.config/containers/systemd"
cat > "$HOME/.config/containers/systemd/docling-serve.container" <<'EOF'
[Unit]
Description=Docling Serve GPU Document Parsing API
After=network-online.target

[Container]
Image=quay.io/docling-project/docling-serve-cu128:latest
AddDevice=nvidia.com/gpu=all
PublishPort=127.0.0.1:5001:5001
Environment=DOCLING_SERVE_ENABLE_UI=1

[Service]
Restart=on-failure

[Install]
WantedBy=default.target
EOF
cat > "$HOME/.config/containers/systemd/qdrant.container" <<'EOF'
[Unit]
Description=Qdrant Local Vector Database
After=network-online.target

[Container]
Image=docker.io/qdrant/qdrant:latest
PublishPort=127.0.0.1:6333:6333
Volume=qdrant-storage:/qdrant/storage

[Service]
Restart=on-failure

[Install]
WantedBy=default.target
EOF
systemctl --user daemon-reload
systemctl --user enable --now docling-serve.service qdrant.service
echo "Docling UI: http://127.0.0.1:5001/ui | Qdrant API: http://127.0.0.1:6333/dashboard"
```

Verify both local RAG services respond:

```bash {"name":"agents-rag-healthcheck","tag":"agents-rag","excludeFromRunAll":"true","interactive":"false"}
curl -fsS http://127.0.0.1:5001/health && echo ""
curl -fsS http://127.0.0.1:6333/healthz && echo ""
```

## Further Reading

- [OpenShell Repository](https://github.com/ai-openshell/openshell)
- [NVIDIA NemoClaw Repository](https://github.com/NVIDIA/NemoClaw)
- [Docling Serve Documentation](https://github.com/docling-project/docling-serve)
- [Qdrant Documentation](https://qdrant.tech/documentation/)
