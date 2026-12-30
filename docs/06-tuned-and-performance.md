---
title: TuneD & Performance
section: Operations & Reference
description: Managing TuneD 2.29.0, the dakota-nvidia-workstation profile, GNOME Power Modes integration via tuned-ppd, and bootc kernel parameter guidance.
order: 30
runme:
  version: v3
skipPrompts: true
---

# TuneD & Performance

The `nvidia-dgx` sysext replaces `power-profiles-daemon` with **TuneD 2.29.0** and **`tuned-ppd`**, giving you workstation-tuned sysctl defaults alongside seamless **GNOME Quick Settings Power Mode** integration.

## Active Profile & GNOME Power Mode Mapping

By default, the sysext activates `dakota-nvidia-workstation` and seeds `/etc/tuned/ppd.conf`:

| GNOME Power Mode | TuneD Profile |
| --- | --- |
| **Power Saver** | `powersave` |
| **Balanced** | `balanced` |
| **Performance** | `dakota-nvidia-workstation` |

The sysext ships a composable profile hierarchy aligned with NVIDIA's TuneD defaults:

| Profile | Inherits | Purpose |
| --- | --- | --- |
| `nvidia-base` | — | Performance CPU governor, `vm.max_map_count`, `inotify` limits, and ARP tuning |
| `dakota-nvidia-workstation` | `throughput-performance,nvidia-base` | Default active profile (`vm.swappiness=10`, `kernel.numa_balancing=0`) |
| `nvidia-workstation-performance` | `dakota-nvidia-workstation` | Alias using the `nvidia-*` naming convention |
| `nvidia-low-latency` | `dakota-nvidia-workstation` | Inference and high-throughput networking (`vm.swappiness=1`, larger TCP buffers, `bbr`/`fq`) |

## Common `tuned-adm` Commands

```bash {"name":"tuned-list-profiles","tag":"sysext-smoke,tuned","interactive":"false"}
tuned-adm list
tuned-adm active
```

Verify active settings and inspect profile details:

```bash {"name":"tuned-verify","tag":"tuned","excludeFromRunAll":"true","interactive":"false"}
tuned-adm verify
tuned-adm profile_info dakota-nvidia-workstation
```

Switch profiles temporarily:

```bash {"name":"tuned-switch-low-latency","tag":"tuned","excludeFromRunAll":"true","interactive":"false"}
sudo tuned-adm profile nvidia-low-latency
tuned-adm active
```

## Creating Custom Profiles

Because `/usr/lib/tuned/profiles/` lives inside the read-only EROFS sysext, **always place custom profiles under `/etc/tuned/profiles/`**:

```bash {"name":"tuned-custom-profile","tag":"tuned","excludeFromRunAll":"true","interactive":"false"}
sudo mkdir -p /etc/tuned/profiles/my-ai-workstation
sudo tee /etc/tuned/profiles/my-ai-workstation/tuned.conf >/dev/null <<'EOF'
[main]
include=dakota-nvidia-workstation
summary=Custom low-swappiness LLM inference profile

[sysctl]
vm.swappiness=1
net.core.rmem_max=268435456
net.core.wmem_max=268435456
EOF

sudo tuned-adm profile my-ai-workstation
tuned-adm verify
```

## Kernel Parameters (`bootc` / UKI Caveat)

> **Warning**
>
> **Project Bluefin boots a signed Unified Kernel Image (UKI) via `systemd-boot` and `bootc`.** TuneD `[bootloader]` directives do not modify Project Bluefin's boot entry.

To inspect the currently booted kernel command line and CPU vulnerability mitigation state:

```bash {"name":"tuned-inspect-cmdline","tag":"sysext-smoke,tuned","interactive":"false"}
cat /proc/cmdline
grep . /sys/devices/system/cpu/vulnerabilities/* | head -n 10
```

If you need custom kernel arguments on a `bootc` system, manage them through your image build's `/usr/lib/bootc/kargs.d/*.toml`. Keep CPU mitigations enabled unless you operate on an isolated, single-tenant workstation and have benchmarked a measurable benefit.

## File Descriptor Limits

The sysext seeds `/etc/security/limits.d/99-nv-limits.conf`:

```text
* soft nofile 500000
* hard nofile 500000
```

Verify active limits in a new shell session with `ulimit -n`.

## Upstream NVIDIA Documentation

- [DGX OS 8 — Managing and Customizing TuneD Profiles](https://docs.nvidia.com/baseos/dgx-os-8-user-guide/8.1.1/managing-and-customizing-tune-d-profiles)
