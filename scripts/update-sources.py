#!/usr/bin/env python3
"""Automate Dakota junction syncing, version bumping, and pin validation."""

from __future__ import annotations

import argparse
import fnmatch
import json
import os
import re
import subprocess
import sys
import tempfile
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

DAKOTA_REPO = "projectbluefin/dakota"
DAKOTA_JUNCTIONS = (
    "elements/freedesktop-sdk.bst",
    "elements/gnome-build-meta.bst",
)
DAKOTA_PLUGIN_FILES = (
    "elements/plugins/buildstream-plugins.bst",
    "elements/plugins/buildstream-plugins-community.bst",
)
DAKOTA_PATCH_QUEUES = (
    "patches/freedesktop-sdk-dakota",
    "patches/gnome-build-meta",
)
KEEP_PATCH_GLOBS = ("01[0-9][0-9]-*",)

SYSEXT_ELS = (
    "sysext/nvidia-dgx.bst",
    "sysext/openshell.bst",
)

_GIT_SOURCE = re.compile(
    r"^(?P<indent>[ \t]*)- kind: (?:git_repo|git)[ \t]*\n"
    r"(?P<body>(?:(?P=indent)[ \t]+.*\n|[ \t]*\n)*)",
    re.MULTILINE,
)


def _github_headers() -> dict[str, str]:
    headers = {
        "Accept": "application/vnd.github+json",
        "User-Agent": "dakota-nvidia-dgx-updater",
    }
    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"
    return headers


def _http_get_text(url: str, headers: dict[str, str] | None = None) -> str:
    req = urllib.request.Request(url, headers=headers or {})
    with urllib.request.urlopen(req, timeout=60) as resp:
        return resp.read().decode("utf-8")


def _reject_symlinks(base: Path, rel: str) -> Path:
    path = base
    for part in Path(rel).parts:
        path = path / part
        if path.is_symlink():
            raise RuntimeError(
                f"{rel}: upstream has a symbolic link at {path.relative_to(base)}"
            )
    return path


def _source_fields(text: str, label: str) -> tuple[re.Match[str], dict[str, str]]:
    match = _GIT_SOURCE.search(text)
    if not match:
        raise RuntimeError(f"{label}: no git source found")
    fields: dict[str, str] = {}
    for line in match.group("body").splitlines():
        key, sep, value = line.strip().partition(":")
        if sep and key in ("ref", "track", "url"):
            fields[key] = value.strip()
    if "ref" not in fields:
        raise RuntimeError(f"{label}: git source has no ref")
    return match, fields


def _update_junction_refs(upstream_root: Path, rel: str) -> None:
    up_path = _reject_symlinks(upstream_root, rel)
    our_path = ROOT / rel
    if not up_path.is_file():
        raise RuntimeError(f"{rel}: missing in upstream checkout")
    if not our_path.is_file():
        raise RuntimeError(f"{rel}: missing locally")

    up_text = up_path.read_text(encoding="utf-8")
    our_text = our_path.read_text(encoding="utf-8")
    _, up_fields = _source_fields(up_text, f"upstream {rel}")
    match, our_fields = _source_fields(our_text, rel)

    body = match.group("body")
    new_body = body
    for key in ("ref", "track"):
        new_val = up_fields.get(key)
        old_val = our_fields.get(key)
        if new_val is None or new_val == old_val:
            continue
        if old_val is None:
            print(f"WARN: {rel}: no local '{key}:' field to update", file=sys.stderr)
            continue
        new_body, count = re.subn(
            rf"^([ \t]*{key}:[ \t]*).*$",
            lambda m, v=new_val: f"{m.group(1)}{v}",
            new_body,
            count=1,
            flags=re.MULTILINE,
        )
        if count != 1:
            raise RuntimeError(f"{rel}: failed to update '{key}:'")
        print(f"{rel}: {key} {old_val} -> {new_val}")

    if new_body != body:
        updated = our_text[: match.start("body")] + new_body + our_text[match.end("body") :]
        our_path.write_text(updated, encoding="utf-8")


def _mirror_patch_queue(upstream_root: Path, rel: str) -> None:
    up_dir = _reject_symlinks(upstream_root, rel)
    if not up_dir.is_dir():
        raise RuntimeError(f"{rel}: patch queue directory missing upstream")
    our_dir = ROOT / rel
    our_dir.mkdir(parents=True, exist_ok=True)

    upstream_files: dict[str, bytes] = {}
    for entry in sorted(up_dir.iterdir()):
        if entry.is_symlink():
            raise RuntimeError(f"{rel}/{entry.name}: upstream symlink rejected")
        if entry.is_file():
            upstream_files[entry.name] = entry.read_bytes()

    for name, data in upstream_files.items():
        dst = our_dir / name
        if not dst.exists() or dst.read_bytes() != data:
            action = "update" if dst.exists() else "add"
            dst.write_bytes(data)
            print(f"{rel}/{name}: {action}")

    for existing in sorted(our_dir.iterdir()):
        if not existing.is_file() or existing.name in upstream_files:
            continue
        if any(fnmatch.fnmatch(existing.name, pat) for pat in KEEP_PATCH_GLOBS):
            print(f"{rel}/{existing.name}: keep (local patch)")
            continue
        existing.unlink()
        print(f"{rel}/{existing.name}: remove")


def follow_dakota() -> None:
    url = (
        f"https://api.github.com/repos/{DAKOTA_REPO}/actions/workflows/build.yml/runs"
        "?branch=testing&event=push&status=success&per_page=1"
    )
    data = json.loads(_http_get_text(url, _github_headers()))
    runs = data.get("workflow_runs") or []
    if not runs:
        raise RuntimeError(f"No successful push build.yml run found for {DAKOTA_REPO}")
    head_sha = runs[0]["head_sha"]
    print(f"Following {DAKOTA_REPO} testing @ {head_sha}")

    with tempfile.TemporaryDirectory(prefix="dakota-upstream-") as tmp:
        tmp_path = Path(tmp)
        subprocess.run(["git", "init", "-q"], cwd=tmp_path, check=True)
        subprocess.run(
            ["git", "remote", "add", "origin", f"https://github.com/{DAKOTA_REPO}.git"],
            cwd=tmp_path,
            check=True,
        )
        subprocess.run(
            ["git", "fetch", "--depth=1", "origin", head_sha],
            cwd=tmp_path,
            check=True,
        )
        subprocess.run(["git", "checkout", "-q", "FETCH_HEAD"], cwd=tmp_path, check=True)

        for rel in DAKOTA_JUNCTIONS:
            _update_junction_refs(tmp_path, rel)

        for rel in DAKOTA_PLUGIN_FILES:
            up_file = _reject_symlinks(tmp_path, rel)
            if not up_file.is_file():
                raise RuntimeError(f"{rel}: missing in upstream checkout")
            our_file = ROOT / rel
            our_file.parent.mkdir(parents=True, exist_ok=True)
            content = up_file.read_bytes()
            if not our_file.exists() or our_file.read_bytes() != content:
                our_file.write_bytes(content)
                print(f"{rel}: updated verbatim")

        for rel in DAKOTA_PATCH_QUEUES:
            _mirror_patch_queue(tmp_path, rel)


def _read_extension_version(sysext_text: str, label: str) -> str:
    match = re.search(r"^\s*extension-version:\s*'([^']+)'\s*$", sysext_text, re.MULTILINE)
    if not match:
        raise ValueError(f"Could not find extension-version in {label}")
    return match.group(1)


def bump_version() -> str:
    today = datetime.now(timezone.utc).strftime("%Y.%m.%d")
    base_tag = f"v{today}"
    res = subprocess.run(
        ["git", "tag", "-l", f"{base_tag}*"],
        cwd=ROOT,
        check=True,
        text=True,
        capture_output=True,
    )
    existing_tags = {line.strip() for line in res.stdout.splitlines() if line.strip()}
    version_file = ROOT / "VERSION"
    current_version = (
        version_file.read_text(encoding="utf-8").strip() if version_file.exists() else ""
    )

    if base_tag not in existing_tags and (existing_tags or current_version != base_tag):
        new_tag = base_tag
    else:
        n = 1
        while f"{base_tag}.{n}" in existing_tags or (
            not existing_tags and current_version == f"{base_tag}.{n}"
        ):
            n += 1
        new_tag = f"{base_tag}.{n}"

    ver_no_v = new_tag.removeprefix("v")
    version_file.write_text(f"{new_tag}\n", encoding="utf-8")

    for sysext_el in SYSEXT_ELS:
        sysext_path = ROOT / "elements" / sysext_el
        sysext_text = sysext_path.read_text(encoding="utf-8")
        updated, count = re.subn(
            r"^(\s*extension-version:\s*)'[^']+'(\s*)$",
            rf"\g<1>'{ver_no_v}'\g<2>",
            sysext_text,
            count=1,
            flags=re.MULTILINE,
        )
        if count != 1:
            raise ValueError(f"Expected single extension-version field in {sysext_el}")
        sysext_path.write_text(updated, encoding="utf-8")
    print(new_tag)
    return new_tag


def check_pins() -> None:
    version_str = (ROOT / "VERSION").read_text(encoding="utf-8").strip().removeprefix("v")
    checked = []
    for sysext_el in SYSEXT_ELS:
        sysext_path = ROOT / "elements" / sysext_el
        if not sysext_path.is_file():
            raise SystemExit(f"MISSING sysext element: elements/{sysext_el}")
        sysext_text = sysext_path.read_text(encoding="utf-8")
        ext_ver = _read_extension_version(sysext_text, sysext_el)
        if version_str != ext_ver:
            raise SystemExit(
                f"VERSION MISMATCH: VERSION is '{version_str}', "
                f"but {sysext_el} extension-version is '{ext_ver}'"
            )
        checked.append(f"elements/{sysext_el}")
    print(f"Pins OK: {', '.join(checked)} present, version={version_str}")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--follow-dakota",
        action="store_true",
        help="Sync Dakota junctions, plugin refs, and patch queues from latest green testing build",
    )
    parser.add_argument(
        "--bump-version",
        action="store_true",
        help="Bump VERSION and extension-version to next UTC CalVer tag",
    )
    parser.add_argument(
        "--check-pins",
        action="store_true",
        help="Offline check that sysext elements exist and VERSION/extension-version match",
    )
    args = parser.parse_args(argv)

    if not any((args.follow_dakota, args.bump_version, args.check_pins)):
        parser.error("Specify at least one action flag")

    if args.follow_dakota:
        follow_dakota()
    if args.bump_version:
        bump_version()
    if args.check_pins:
        check_pins()
    return 0


if __name__ == "__main__":
    sys.exit(main())
