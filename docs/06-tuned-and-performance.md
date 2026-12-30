---
title: TuneD & Performance
section: Operations & Reference
description: "TuneD 2.29.0 profiles, tuned-ppd GNOME Power Mode mapping, custom /etc/tuned/profiles, and bootc kargs notes."
order: 30
runme:
  version: v3
skipPrompts: true
---

# TuneD & Performance

`nvidia-dgx` replaces `power-profiles-daemon` with **TuneD 2.29.0** and **`tuned-ppd`**. Default active profile: `dakota-nvidia-workstation`.

| GNOME Power Mode | TuneD Profile |
| --- | --- |
| **Power Saver** | `powersave` |
| **Balanced** | `balanced` |
| **Performance** | `dakota-nvidia-workstation` |

| Profile | Inherits | Key Tuning |
| --- | --- | --- |
| `nvidia-base` | — | Performance CPU governor, `vm.max_map_count`, `inotify`, ARP |
| `dakota-nvidia-workstation` | `throughput-performance,nvidia-base` | `vm.swappiness=10`, `kernel.numa_balancing=0` |
| `nvidia-workstation-performance` | `dakota-nvidia-workstation` | Alias |
| `nvidia-low-latency` | `dakota-nvidia-workstation` | `vm.swappiness=1`, larger TCP buffers, `bbr`/`fq` |

```bash {"name":"tuned-list-profiles","tag":"sysext-smoke,tuned","interactive":"false"}
tuned-adm list
tuned-adm active
```

```bash {"name":"tuned-verify","tag":"tuned","excludeFromRunAll":"true","interactive":"false"}
tuned-adm verify
tuned-adm profile_info dakota-nvidia-workstation
```

```bash {"name":"tuned-switch-low-latency","tag":"tuned","excludeFromRunAll":"true","interactive":"false"}
sudo tuned-adm profile nvidia-low-latency
tuned-adm active
```

## Custom Profiles

`/usr/lib/tuned/profiles/` is read-only inside the sysext. Put custom profiles under `/etc/tuned/profiles/`:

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

## Kernel Arguments & Limits

TuneD `[bootloader]` directives do not modify Project Bluefin's signed UKI. Manage custom kargs via `/usr/lib/bootc/kargs.d/*.toml` in your `bootc` image build.

```bash {"name":"tuned-inspect-cmdline","tag":"sysext-smoke,tuned","interactive":"false"}
cat /proc/cmdline
grep . /sys/devices/system/cpu/vulnerabilities/* | head -n 10
```

`/etc/security/limits.d/99-nv-limits.conf` seeds `nofile = 500000` (verify with `ulimit -n`).
