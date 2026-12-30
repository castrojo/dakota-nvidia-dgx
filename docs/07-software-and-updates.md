---
title: Software & Updates
section: Operations & Reference
description: "Project Bluefin workstation operations: bootc OS upgrades, signed sysext updates and rollback, Homebrew, Flatpak, firmware, networking, and air-gapped workflows."
order: 31
runme:
  version: v3
skipPrompts: true
---

# Software & Updates

Project Bluefin manages the OS, GPU toolkit, CLI tools, desktop apps, and containers through clean, dedicated layers.

## Project Bluefin Workstation Operations

| Task | Tool | Command / Location |
| --- | --- | --- |
| **Host OS & NVIDIA driver updates** | `bootc` | `sudo bootc upgrade` (rollback: `sudo bootc rollback`) |
| **DGX sysext toolkit updates** | `updatectl` (`systemd-sysupdate`) | `sudo updatectl update component:nvidia-dgx` |
| **Desktop GUI apps** | **Bazaar** / Flatpak | `flatpak install flathub <app-id>` |
| **CLI & AI tools** | Homebrew | `brew install <formula>` (preinstalls `llmman` & `runme`) |
| **CUDA compilers, `cuda-gdb`, Nsight** | Podman + CDI | `nvcr.io/nvidia/cuda:13.5.1-devel-ubuntu26.04` |
| **AI/ML & data science frameworks** | Podman + CDI | NGC containers (see [Workload Catalog](workloads/00-workload-catalog.md)) |
| **Persistent GPU services** | Podman Quadlets | `~/.config/containers/systemd/` (`systemctl --user`) |
| **Networking, VLANs, DNS** | NetworkManager | GNOME Settings -> Network or `nmcli` |
| **Firmware updates** | LVFS / `fwupd` | `fwupdmgr refresh && fwupdmgr get-updates && fwupdmgr update` |
| **Stack versions & GPU health** | `nvidia-dgx-status` / DCGM | `nvidia-dgx-status`, `dcgmi`, `nvtop`, `bootc status`, `updatectl list` |

## Verify the NVIDIA Homebrew Preinstall Brewfile

```bash {"name":"updates-check-brewfile","tag":"ci,updates","interactive":"false"}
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
grep -q 'runme' "$bf"
echo "Verified Brewfile: $bf"
cat "$bf"
```

## Host OS Upgrades & Rollback (`bootc`)

The host OS and NVIDIA kernel modules update together as a single OCI image:

```bash {"name":"updates-bootc-status","tag":"sysext-smoke,updates","interactive":"false"}
command -v bootc >/dev/null && bootc status || echo "bootc not present in this environment"
```

To upgrade and roll back:

```bash {"name":"updates-bootc-upgrade","tag":"updates","excludeFromRunAll":"true","interactive":"false"}
sudo bootc upgrade
# If an update misbehaves, revert to the previous deployment:
# sudo bootc rollback
```

## Signed Sysext Updates & Rollback (`systemd-sysupdate`)

The `nvidia-dgx` sysext updates independently from the host image via signed `dm-verity` DDIs:

```bash {"name":"updates-sysext-update","tag":"updates","excludeFromRunAll":"true","interactive":"false"}
# Enable automatic periodic updates
sudo systemctl enable --now systemd-sysupdate-update.timer

# List installed component versions
updatectl list

# Pull and apply the latest signed release
sudo updatectl update component:nvidia-dgx
```

`InstancesMax=2` retains the previous `.raw` image inside `/var/lib/extensions/nvidia-dgx.raw.v/`. To roll back, remove the newer `.raw` file inside that directory and run:

```bash {"name":"updates-sysext-rollback","tag":"updates","excludeFromRunAll":"true","interactive":"false"}
sudo systemd-sysext --image-policy=root=signed refresh
```

## Firmware Updates

Manage UEFI, system, and supported NVMe firmware via **LVFS / `fwupd`**:

```bash {"name":"updates-fwupd","tag":"updates","excludeFromRunAll":"true","interactive":"false"}
fwupdmgr refresh
fwupdmgr get-updates
fwupdmgr update
```

For enterprise add-in NICs such as ConnectX-7/8 or BlueField-3, refer to the [NVIDIA Networking Firmware Downloads](https://network.nvidia.com/support/firmware/firmware-downloads/) portal (`mstflint` / MFT).

## Networking, Proxies & Connectivity

Use **NetworkManager** (`nmcli` or GNOME Settings) for static IPs, VLANs, and DNS configuration. If your environment requires an HTTP(S) proxy:

- Set `http_proxy`, `https_proxy`, and `no_proxy` (both lowercase and uppercase) in `/etc/environment` for OS tools and shells.
- Configure `systemd` drop-ins under `/etc/systemd/system/<service>.d/` for daemons that pull over HTTPS.

### Outbound HTTPS (443) Endpoints

| Purpose | Endpoints |
| --- | --- |
| **NVIDIA NGC Containers** | `nvcr.io` |
| **Host OS & Sysext Updates** | `ghcr.io`, `github.com`, `objects.githubusercontent.com` |
| **Desktop & CLI Software** | `flathub.org`, `dl.flathub.org`, `formulae.brew.sh` |
| **Time & DNS** | UDP 53 (DNS), UDP 123 (NTP) |

## Air-Gapped Deployments

For offline workstations, stage three sets of artifacts on removable media or an internal mirror:

1. **Host OS:** mirror the `dakota-nvidia` OCI image in an internal registry or transfer via `skopeo`.
2. **Sysext DDI:** copy `nvidia-dgx-*.raw.zst`, `SHA256SUMS`, `SHA256SUMS.gpg`, and `nvidia-dgx-sysext-verity.crt` from the GitHub Release, verify with `gpgv`, decompress to `/var/lib/extensions/nvidia-dgx.raw.v/`, and run `sudo systemd-sysext --image-policy=root=signed refresh`.
3. **Containers:** transfer NGC images via `skopeo copy` / `podman load` as documented in [Containers & Podman](03-containers-podman.md).
