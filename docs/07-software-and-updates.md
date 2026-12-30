---
title: Software & Updates
section: Operations & Reference
description: "Updating and rolling back bootc, nvidia-dgx, openshell, firmware, and offline transfers."
order: 31
runme:
  version: v3
skipPrompts: true
---

# Software & Updates

| Layer | Tool | Command |
| --- | --- | --- |
| **Host OS & NVIDIA driver** | `bootc` | `sudo bootc upgrade` / `sudo bootc rollback` |
| **DGX sysext** | `updatectl` | `sudo updatectl update component:nvidia-dgx` |
| **OpenShell sysext** | `updatectl` | `sudo updatectl update component:openshell` |
| **CLI tools (`llmman`, `runme`)** | Homebrew | `/usr/share/ublue-os/homebrew/preinstall.d/nvidia-dgx.Brewfile` |
| **Firmware** | `fwupd` | `fwupdmgr refresh && fwupdmgr get-updates && fwupdmgr update` |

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

## Host OS (`bootc`)

```bash {"name":"updates-bootc-status","tag":"sysext-smoke,updates","interactive":"false"}
command -v bootc >/dev/null && bootc status || echo "bootc not present in this environment"
```

```bash {"name":"updates-bootc-upgrade","tag":"updates","excludeFromRunAll":"true","interactive":"false"}
sudo bootc upgrade
# sudo bootc rollback
```

## Signed Sysext Updates & Rollback (`systemd-sysupdate`)

`just install` and `just install-openshell` enable `systemd-sysupdate-update.timer` automatically (disabled on uninstall when no other `sysupdate` components remain).

```bash {"name":"updates-sysext-update","tag":"updates","excludeFromRunAll":"true","interactive":"false"}
updatectl list
sudo updatectl update component:nvidia-dgx
sudo updatectl update component:openshell
```

`InstancesMax=2` retains the previous `.raw` inside `/var/lib/extensions/<name>.raw.v/`. Delete the newer `.raw` and refresh to roll back:

```bash {"name":"updates-sysext-rollback","tag":"updates","excludeFromRunAll":"true","interactive":"false"}
sudo systemd-sysext --image-policy=root=signed refresh
```

## Firmware

```bash {"name":"updates-fwupd","tag":"updates","excludeFromRunAll":"true","interactive":"false"}
fwupdmgr refresh
fwupdmgr get-updates
fwupdmgr update
```

## Outbound HTTPS (443) Endpoints

| Purpose | Hosts |
| --- | --- |
| **NVIDIA NGC** | `nvcr.io` |
| **OpenShell Images** | `quay.io` |
| **Host OS & Sysext Releases** | `ghcr.io`, `github.com`, `objects.githubusercontent.com` |
| **Flatpak & Homebrew** | `flathub.org`, `dl.flathub.org`, `formulae.brew.sh` |

## Air-Gapped Transfer

1. Mirror the `dakota-nvidia` OCI image via `skopeo`.
2. Copy `{nvidia-dgx,openshell}-*.raw.zst`, `SHA256SUMS`, `SHA256SUMS.gpg`, and `nvidia-dgx-sysext-verity.crt`, verify with `gpgv`, decompress into `/var/lib/extensions/<name>.raw.v/`, and run `sudo systemd-sysext --image-policy=root=signed refresh`.
3. Transfer container images via `skopeo copy` / `podman load` (see [Containers & Podman](03-containers-podman.md)).
