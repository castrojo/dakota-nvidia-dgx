---
title: Testing with Runme
section: Operations & Reference
description: "Run and validate documentation cells from Markdown using Runme."
order: 34
runme:
  version: v3
skipPrompts: true
---

# Testing with Runme

Runbooks are installed at `/usr/share/doc/nvidia-dgx/runbooks/` and executed with [**Runme**](https://docs.runme.dev/) (`runme` is preinstalled via `nvidia-dgx.Brewfile`).

```bash {"name":"runme-version-check","tag":"sysext-smoke,runme","interactive":"false"}
runme --version
```

## Tags

| Tag | GPU? | Verifies |
| --- | --- | --- |
| `ci` | No | `skopeo inspect --raw` manifests, Podman Quadlet `--dryrun`, config/Brewfile checks |
| `sysext-smoke` | No | Installed CLIs (`nvcc`, `nvidia-ctk`, `dcgmi`, `nvidia-mig-parted`, `tuned-adm`, `llmman`, `runme`, `openshell`, `openshell-gateway`, `openshell-prover`) |
| `gpu-smoke` | Yes | Fast (<60s) GPU execution checks |
| *(per-workload)* | Depends | `agents-rag`, `openshell`, `llmman`, `vllm`, `pytorch`, `tensorrt`, `multimodal`, `rapids`, `cuda`, `dcgm` |

Long-running servers, interactive shells, and large downloads set `excludeFromRunAll="true"`.

## Commands

```bash {"name":"runme-list-installed","tag":"runme","excludeFromRunAll":"true","interactive":"false"}
(cd /usr/share/doc/nvidia-dgx/runbooks && runme list)
```

```bash {"name":"runme-run-single","tag":"runme","excludeFromRunAll":"true","interactive":"false"}
(cd /usr/share/doc/nvidia-dgx/runbooks && runme run overview-status)
```

```bash {"name":"runme-run-gpu-smoke","tag":"runme","excludeFromRunAll":"true","interactive":"false"}
(cd /usr/share/doc/nvidia-dgx/runbooks && runme run --all --tag=gpu-smoke --skip-prompts)
```

```bash {"name":"runme-just-helpers","tag":"runme","excludeFromRunAll":"true","interactive":"false"}
just docs-validate
just test-docs-ci
just test-workloads
just test-workloads pytorch
```
