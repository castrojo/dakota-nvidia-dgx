---
title: Testing with Runme
section: Operations & Reference
description: Execute and validate every hero workload and documentation cell directly from Markdown using Runme.
order: 34
runme:
  version: v3
skipPrompts: true
---

# Testing with Runme

Every code block in this documentation with a `runme run <name>` badge is an executable [**Runme**](https://docs.runme.dev/) notebook cell. The exact same Markdown files that render this offline web guide are shipped inside the sysext at `/usr/share/doc/nvidia-dgx/runbooks/` and executed automatically in CI.

## Preinstalled on Project Bluefin

The `nvidia-dgx.Brewfile` preinstalls **`runme`** alongside **`llmman`** via Homebrew with zero impact on the sysext image size.

```bash {"name":"runme-version-check","tag":"sysext-smoke,runme","interactive":"false"}
runme --version
```

## Runme Tag Tiers

Every executable cell carries one or more tags so you can run the right checks for your environment:

| Tag | Requires GPU? | Where It Runs | What It Verifies |
| --- | --- | --- | --- |
| `ci` | No | GitHub Actions (`ubuntu-26.04`) & weekly drift check | Live container manifest checks (`skopeo inspect --raw`), Podman Quadlet dry-runs, and Brewfile checks |
| `sysext-smoke` | No | Any Project Bluefin host with the sysext merged | Installed CLI tools (`nvcc`, `nvidia-ctk`, `dcgmi`, `nvidia-mig-parted`, `tuned-adm`, `llmman`, `runme`) |
| `gpu-smoke` | Yes | NVIDIA workstation | Fast (<60s) real-GPU smoke assertion for every Hero Workload page |
| *(per-workload)* | Depends | NVIDIA workstation | Targeted tags like `pytorch`, `vllm`, `tensorrt`, `rapids`, `cuda`, `dcgm` |

Long-running servers, interactive shells, JupyterLab sessions, and multi-gigabyte model downloads carry `excludeFromRunAll="true"` so `runme run --all` never hangs or fills your disk.

## Common Commands

List all runnable cells in the installed runbooks:

```bash {"name":"runme-list-installed","tag":"runme","excludeFromRunAll":"true","interactive":"false"}
(cd /usr/share/doc/nvidia-dgx/runbooks && runme list)
```

Run a single named cell from any page:

```bash {"name":"runme-run-single","tag":"runme","excludeFromRunAll":"true","interactive":"false"}
(cd /usr/share/doc/nvidia-dgx/runbooks && runme run overview-status)
```

Run all fast GPU smoke tests on your NVIDIA workstation (or target a single workload tag):

```bash {"name":"runme-run-gpu-smoke","tag":"runme","excludeFromRunAll":"true","interactive":"false"}
(cd /usr/share/doc/nvidia-dgx/runbooks && runme run --all --tag=gpu-smoke --skip-prompts)
```

Run the repository helper script from a clone of `dakota-nvidia-dgx`:

```bash {"name":"runme-just-helpers","tag":"runme","excludeFromRunAll":"true","interactive":"false"}
# Static validation (links, bash -n, unique cell names, forbidden terms)
just docs-validate

# No-GPU CI checks (container manifests + Quadlet dry-runs)
just test-docs-ci

# Real-GPU workload smoke tests (or pass a tag such as pytorch or vllm)
just test-workloads
just test-workloads pytorch
```

## Continuous Validation in CI

- On every pull request and push to `main`, GitHub Actions runs `scripts/test-docs-runme.sh --mode=validate` and `--mode=ci` on standard `ubuntu-26.04` runners.
- A weekly scheduled workflow (`docs-drift.yml`) re-runs `--mode=ci` so stale NGC or GHCR container tags are caught automatically between releases.
- `skopeo inspect --raw` fetches only the small JSON manifest (~1–15 KiB) — it never pulls container image layers.
