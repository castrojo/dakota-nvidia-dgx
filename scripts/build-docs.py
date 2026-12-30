#!/usr/bin/env python3
"""Build a self-contained single-file offline HTML docs site from docs/*.md.

Uses Python 3 stdlib only and emits zero external asset references so the
resulting HTML works seamlessly offline and through Flatpak's document portal
(xdg-open /usr/share/doc/nvidia-dgx/index.html).
"""

from __future__ import annotations

import argparse
import html
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]

CALLOUT_RE = re.compile(
    r"^\s*>\s*\*\*(Note|Info|Tip|Warning|Caution)\*\*\s*$", re.IGNORECASE
)
HEADING_RE = re.compile(r"^(#{1,4})\s+(.*?)\s*#*\s*$")
CI_HEADING_RE = re.compile(r"\(CI\)\s*$", re.IGNORECASE)
FENCE_RE = re.compile(r"^```([a-zA-Z0-9_+-]*)(?:\s+(\{.*\}))?\s*$")
KV_ATTR_RE = re.compile(r'([a-zA-Z_][a-zA-Z0-9_-]*)\s*=\s*(?:"([^"]*)"|\'([^\']*)\'|([^\s,}]+))')
MD_LINK_RE = re.compile(r"\[[^\]]+\]\(([^)]+)\)")
HR_RE = re.compile(r"^(?:---+|\*\*\*+|___+)\s*$")
UL_RE = re.compile(r"^(\s*)[-*+]\s+(.*)$")
OL_RE = re.compile(r"^(\s*)\d+\.\s+(.*)$")
TABLE_SEP_RE = re.compile(r"^\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\s*$")
INLINE_TOKEN_RE = re.compile(
    r"(`[^`]+`|\*\*[^*]+\*\*|\*[^*\n]+\*|\[[^\]]+\]\([^)]+\))"
)

FORBIDDEN_DOC_PATTERNS: list[tuple[str, str]] = [
    (r"\bapt-get\b", "legacy apt-get command"),
    (r"\bapt\s+(?:install|update|upgrade|full-upgrade|remove|purge|search)\b", "legacy apt command"),
    (r"/etc/apt/", "legacy /etc/apt path"),
    (r"\bdpkg\b", "legacy dpkg command"),
    (r"\bnetplan\b", "legacy netplan reference"),
    (r"\bdocker\s+(?:run|pull|login|build|compose)\b", "legacy docker command"),
    (r"\bdocker\.io\b(?!/)", "legacy docker.io package"),
    (r"\bdocker-compose\b", "legacy docker-compose reference"),
    (r"\bollama\b", "deprecated ollama reference (use llmman)"),
    (r"\bdistrobox\b", "deprecated distrobox reference (use podman + CDI)"),
    (r":Z\b", "SELinux :Z mount label"),
    (r",Z\b", "SELinux ,Z mount label"),
    (r"\bimmutable\b", "forbidden jargon: immutable"),
    (r"\bimmutability\b", "forbidden jargon: immutability"),
    (r"\batomic\b", "forbidden jargon: atomic"),
    (r"Bluefin Dakota", "incorrect brand name (use Project Bluefin)"),
    (r"Ubuntu DGX OS", "legacy Ubuntu DGX OS comparison"),
    (r"Ubuntu BaseOS", "legacy Ubuntu BaseOS reference"),
    (r"\bGRUB\b", "legacy GRUB reference"),
]


def slugify(text: str) -> str:
    s = re.sub(r"`([^`]*)`", r"\1", text)
    s = re.sub(r"<[^>]+>", "", s)
    s = s.lower()
    s = re.sub(r"[^a-z0-9]+", "-", s).strip("-")
    return s or "section"


def page_slug_from_filename(name: str) -> str:
    stem = Path(name).stem
    return re.sub(r"^\d+[-_]", "", stem)


def parse_fence_attrs(raw: str | None) -> dict[str, Any]:
    if not raw:
        return {}
    raw = raw.strip()
    if raw.startswith("{") and raw.endswith("}"):
        try:
            obj = json.loads(raw)
            if isinstance(obj, dict):
                return obj
        except json.JSONDecodeError:
            pass
        inner = raw[1:-1]
    else:
        inner = raw
    attrs: dict[str, Any] = {}
    for m in KV_ATTR_RE.finditer(inner):
        key = m.group(1)
        val = m.group(2) if m.group(2) is not None else (m.group(3) if m.group(3) is not None else m.group(4))
        attrs[key] = val
    return attrs


def parse_tags(attrs: dict[str, Any]) -> list[str]:
    raw_tag = attrs.get("tag") or attrs.get("tags") or ""
    if isinstance(raw_tag, list):
        return [str(t).strip() for t in raw_tag if str(t).strip()]
    return [t.strip() for t in str(raw_tag).split(",") if t.strip()]


def parse_frontmatter(text: str) -> tuple[dict[str, Any], str]:
    text = text.replace("\r\n", "\n")
    if not text.startswith("---\n"):
        return {}, text
    end = text.find("\n---\n", 4)
    if end == -1:
        return {}, text
    raw_meta = text[4:end]
    body = text[end + 5 :]
    meta: dict[str, Any] = {}
    for raw_line in raw_meta.splitlines():
        # Skip nested YAML keys (e.g. Runme's `runme:\n  version: v3`).
        if not raw_line.strip() or raw_line.lstrip().startswith("#"):
            continue
        if raw_line[0] in (" ", "\t"):
            continue
        line = raw_line.strip()
        if ":" not in line:
            continue
        k, _, v = line.partition(":")
        k = k.strip()
        v = v.strip().strip('"').strip("'")
        if k == "order":
            try:
                meta[k] = int(v)
            except ValueError:
                meta[k] = 999
        elif k == "runme":
            continue
        else:
            meta[k] = v
    return meta, body


def sanitize_and_rewrite_url(
    raw_url: str, file_to_slug: dict[str, str], current_rel: str = ""
) -> tuple[str, bool]:
    url = raw_url.strip()
    if not url:
        return "#", False
    lower = url.lower()
    if lower.startswith(("javascript:", "data:", "vbscript:")):
        return "#", False
    if lower.startswith(("http://", "https://", "mailto:")):
        return url, True
    if url.startswith("#"):
        return url, False
    # Rewrite internal .md links (with optional #anchor) to SPA hash routes.
    path_part, _, frag = url.partition("#")
    if current_rel and path_part:
        resolved = Path(current_rel).parent / path_part
        # Normalize .. segments without touching the filesystem.
        parts: list[str] = []
        for seg in resolved.parts:
            if seg in ("", "."):
                continue
            if seg == "..":
                if parts:
                    parts.pop()
            else:
                parts.append(seg)
        norm = "/".join(parts)
        if norm in file_to_slug:
            target = f"#{file_to_slug[norm]}"
            if frag:
                target = f"{target}/{slugify(frag)}"
            return target, False
    base = Path(path_part).name
    if path_part in file_to_slug:
        target = f"#{file_to_slug[path_part]}"
        if frag:
            target = f"{target}/{slugify(frag)}"
        return target, False
    if base in file_to_slug:
        target = f"#{file_to_slug[base]}"
        if frag:
            target = f"{target}/{slugify(frag)}"
        return target, False
    if path_part.endswith(".md"):
        target = f"#{page_slug_from_filename(base)}"
        if frag:
            target = f"{target}/{slugify(frag)}"
        return target, False
    return url, False


def render_inline(
    text: str, file_to_slug: dict[str, str], current_rel: str = ""
) -> str:
    parts: list[str] = []
    pos = 0
    for m in INLINE_TOKEN_RE.finditer(text):
        if m.start() > pos:
            parts.append(html.escape(text[pos : m.start()]))
        tok = m.group(0)
        if tok.startswith("`") and tok.endswith("`"):
            parts.append(f"<code>{html.escape(tok[1:-1])}</code>")
        elif tok.startswith("**") and tok.endswith("**"):
            inner = render_inline(tok[2:-2], file_to_slug, current_rel)
            parts.append(f"<strong>{inner}</strong>")
        elif tok.startswith("*") and tok.endswith("*"):
            inner = render_inline(tok[1:-1], file_to_slug, current_rel)
            parts.append(f"<em>{inner}</em>")
        elif tok.startswith("["):
            sep = tok.find("](")
            label = tok[1:sep]
            raw_url = tok[sep + 2 : -1]
            href, is_ext = sanitize_and_rewrite_url(raw_url, file_to_slug, current_rel)
            label_html = render_inline(label, file_to_slug, current_rel)
            if is_ext:
                parts.append(
                    f'<a href="{html.escape(href, quote=True)}" target="_blank" '
                    f'rel="noopener noreferrer">{label_html}</a>'
                )
            else:
                parts.append(f'<a href="{html.escape(href, quote=True)}">{label_html}</a>')
        else:
            parts.append(html.escape(tok))
        pos = m.end()
    if pos < len(text):
        parts.append(html.escape(text[pos:]))
    return "".join(parts)


def split_table_row(line: str) -> list[str]:
    s = line.strip()
    if s.startswith("|"):
        s = s[1:]
    if s.endswith("|"):
        s = s[:-1]
    return [cell.strip() for cell in s.split("|")]


def strip_markdown_for_search(md: str) -> str:
    s = re.sub(r"```[a-zA-Z0-9_+-]*(?:\s+\{[^}]*\})?\n", " ", md)
    s = s.replace("```", " ")
    s = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", s)
    s = re.sub(r"[#>*_|`]", " ", s)
    s = re.sub(r"\s+", " ", s)
    return s.strip()


def strip_ci_blocks_for_html(md: str) -> str:
    """Strip CI-only Runme sections and `tag`='ci' cells from HTML/TOC/search output.

    Source Markdown files retain all CI cells for `runme run --all --tag=ci` and
    `build-docs.py --check`, while rendered HTML stays focused on end-user docs.
    """
    lines = md.splitlines()
    out: list[str] = []
    i = 0
    n = len(lines)
    in_ci_comment = False

    while i < n:
        line = lines[i]
        stripped = line.strip()

        if stripped == "<!-- ci-only:start -->":
            in_ci_comment = True
            i += 1
            continue
        if stripped == "<!-- ci-only:end -->":
            in_ci_comment = False
            i += 1
            continue
        if in_ci_comment:
            i += 1
            continue

        hm = HEADING_RE.match(line)
        if hm and CI_HEADING_RE.search(hm.group(2).strip()):
            sec_level = len(hm.group(1))
            i += 1
            in_fence = False
            while i < n:
                cur = lines[i]
                if in_fence:
                    if cur.startswith("```"):
                        in_fence = False
                    i += 1
                    continue
                if FENCE_RE.match(cur):
                    in_fence = True
                    i += 1
                    continue
                nhm = HEADING_RE.match(cur)
                if nhm and len(nhm.group(1)) <= sec_level:
                    break
                i += 1
            continue

        fm = FENCE_RE.match(line)
        if fm:
            attrs = parse_fence_attrs(fm.group(2))
            tags = [t.lower() for t in parse_tags(attrs)]
            fence_lines = [line]
            i += 1
            while i < n and not lines[i].startswith("```"):
                fence_lines.append(lines[i])
                i += 1
            if i < n:
                fence_lines.append(lines[i])
                i += 1
            if "ci" not in tags:
                out.extend(fence_lines)
            continue

        out.append(line)
        i += 1

    return "\n".join(out)


def render_markdown(
    md: str, page_slug: str, file_to_slug: dict[str, str], current_rel: str = ""
) -> tuple[str, list[dict[str, Any]]]:
    lines = md.splitlines()
    out: list[str] = []
    toc: list[dict[str, Any]] = []
    seen_ids: dict[str, int] = {}
    i = 0
    n = len(lines)

    def unique_id(text: str) -> str:
        base = slugify(text)
        cnt = seen_ids.get(base, 0)
        seen_ids[base] = cnt + 1
        return base if cnt == 0 else f"{base}-{cnt + 1}"

    def is_block_start(idx: int) -> bool:
        if idx >= n:
            return True
        ln = lines[idx]
        if not ln.strip():
            return True
        if FENCE_RE.match(ln) or HEADING_RE.match(ln) or HR_RE.match(ln):
            return True
        if ln.lstrip().startswith(">"):
            return True
        if UL_RE.match(ln) or OL_RE.match(ln):
            return True
        if "|" in ln and idx + 1 < n and TABLE_SEP_RE.match(lines[idx + 1]):
            return True
        return False

    while i < n:
        line = lines[i]
        if not line.strip():
            i += 1
            continue

        # Fenced code block (supports optional Runme {...} attributes)
        fm = FENCE_RE.match(line)
        if fm:
            lang = fm.group(1) or "text"
            attrs = parse_fence_attrs(fm.group(2))
            cell_name = str(attrs.get("name") or "").strip()
            tags = parse_tags(attrs)
            code_lines: list[str] = []
            i += 1
            while i < n and not lines[i].startswith("```"):
                code_lines.append(lines[i])
                i += 1
            if i < n:
                i += 1
            code_text = html.escape("\n".join(code_lines))
            out.append(
                f'<div class="code-block">'
                f'<div class="code-header">'
                f'<span class="code-header-left">'
                f'<span class="code-lang">{html.escape(lang)}</span>'
                f'</span>'
                f'<button type="button" class="copy-btn" aria-label="Copy code">'
                f'<span class="copy-label">Copy</span></button>'
                f'</div>'
                f'<pre><code>{code_text}</code></pre>'
                f'</div>'
            )
            continue

        # Heading
        hm = HEADING_RE.match(line)
        if hm:
            level = len(hm.group(1))
            raw_title = hm.group(2).strip()
            hid = unique_id(raw_title)
            title_html = render_inline(raw_title, file_to_slug, current_rel)
            if level in (2, 3):
                toc.append(
                    {
                        "level": level,
                        "id": hid,
                        "text": re.sub(r"`([^`]*)`", r"\1", raw_title),
                    }
                )
            if level == 1:
                # Page H1 is rendered in the article header; keep semantic h1 only if missing
                i += 1
                continue
            anchor = f"#{page_slug}/{hid}"
            out.append(
                f'<h{level} id="{html.escape(hid, quote=True)}">'
                f'{title_html}'
                f'<a class="heading-anchor" href="{html.escape(anchor, quote=True)}" '
                f'aria-label="Link to section">#</a>'
                f'</h{level}>'
            )
            i += 1
            continue

        # Horizontal rule
        if HR_RE.match(line):
            out.append("<hr>")
            i += 1
            continue

        # Blockquote / Callout
        if line.lstrip().startswith(">"):
            bq_lines: list[str] = []
            while i < n and lines[i].lstrip().startswith(">"):
                bq_lines.append(re.sub(r"^\s*>\s?", "", lines[i]))
                i += 1
            callout_kind = None
            if bq_lines:
                cm = re.match(
                    r"^\*\*(Note|Info|Tip|Warning|Caution)\*\*\s*$",
                    bq_lines[0].strip(),
                    re.IGNORECASE,
                )
                if cm:
                    callout_kind = cm.group(1).lower()
                    bq_lines = bq_lines[1:]
            inner_md = "\n".join(bq_lines).strip()
            inner_html, _ = render_markdown(inner_md, page_slug, file_to_slug, current_rel)
            if callout_kind:
                label = callout_kind.capitalize()
                out.append(
                    f'<aside class="callout callout-{callout_kind}">'
                    f'<div class="callout-title">{label}</div>'
                    f'<div class="callout-body">{inner_html}</div>'
                    f'</aside>'
                )
            else:
                out.append(f"<blockquote>{inner_html}</blockquote>")
            continue

        # Pipe table
        if "|" in line and i + 1 < n and TABLE_SEP_RE.match(lines[i + 1]):
            headers = split_table_row(line)
            i += 2
            rows: list[list[str]] = []
            while i < n and lines[i].strip() and "|" in lines[i]:
                rows.append(split_table_row(lines[i]))
                i += 1
            thead = "".join(
                f"<th>{render_inline(h, file_to_slug, current_rel)}</th>" for h in headers
            )
            tbody_rows = []
            for r in rows:
                cells = []
                for idx in range(len(headers)):
                    val = r[idx] if idx < len(r) else ""
                    cells.append(f"<td>{render_inline(val, file_to_slug, current_rel)}</td>")
                tbody_rows.append(f"<tr>{''.join(cells)}</tr>")
            out.append(
                f'<div class="table-wrap"><table><thead><tr>{thead}</tr></thead>'
                f'<tbody>{"".join(tbody_rows)}</tbody></table></div>'
            )
            continue

        # Unordered or ordered list (supports simple nesting)
        if UL_RE.match(line) or OL_RE.match(line):
            list_html, i = parse_list(lines, i, file_to_slug, current_rel)
            out.append(list_html)
            continue

        # Paragraph
        para_lines = [line.strip()]
        i += 1
        while i < n and not is_block_start(i):
            para_lines.append(lines[i].strip())
            i += 1
        out.append(f"<p>{render_inline(' '.join(para_lines), file_to_slug, current_rel)}</p>")

    return "\n".join(out), toc


def parse_list(
    lines: list[str], start: int, file_to_slug: dict[str, str], current_rel: str = ""
) -> tuple[str, int]:
    n = len(lines)
    m0 = UL_RE.match(lines[start])
    is_ul = m0 is not None
    if m0 is None:
        m0 = OL_RE.match(lines[start])
    assert m0 is not None
    base_indent = len(m0.group(1))
    tag = "ul" if is_ul else "ol"
    items: list[str] = []
    i = start
    pat = UL_RE if is_ul else OL_RE

    while i < n:
        ln = lines[i]
        if not ln.strip():
            # Allow blank line inside list only if the next non-blank line continues this list
            j = i + 1
            while j < n and not lines[j].strip():
                j += 1
            if j < n:
                nm = pat.match(lines[j])
                if nm and len(nm.group(1)) == base_indent:
                    i = j
                    continue
            break
        m = pat.match(ln)
        if m and len(m.group(1)) == base_indent:
            item_parts = [render_inline(m.group(2).strip(), file_to_slug, current_rel)]
            i += 1
            while i < n and lines[i].strip():
                nxt = lines[i]
                nxt_ul = UL_RE.match(nxt)
                nxt_ol = OL_RE.match(nxt)
                nxt_m = nxt_ul or nxt_ol
                if nxt_m:
                    nxt_indent = len(nxt_m.group(1))
                    if nxt_indent > base_indent:
                        sub_html, i = parse_list(lines, i, file_to_slug, current_rel)
                        item_parts.append(sub_html)
                        continue
                    break
                if len(nxt) - len(nxt.lstrip()) > base_indent:
                    item_parts.append(" " + render_inline(nxt.strip(), file_to_slug, current_rel))
                    i += 1
                else:
                    break
            items.append(f"<li>{''.join(item_parts)}</li>")
        else:
            break

    return f"<{tag}>{''.join(items)}</{tag}>", i


def discover_md_files(docs_dir: Path) -> list[Path]:
    files = []
    for p in sorted(docs_dir.rglob("*.md")):
        if "assets" in p.relative_to(docs_dir).parts:
            continue
        files.append(p)
    return files


def load_pages(docs_dir: Path) -> list[dict[str, Any]]:
    md_files = discover_md_files(docs_dir)
    if not md_files:
        raise SystemExit(f"ERROR: No Markdown files found in {docs_dir}")

    file_to_slug: dict[str, str] = {}
    for p in md_files:
        rel = p.relative_to(docs_dir).as_posix()
        slug = page_slug_from_filename(p.name)
        file_to_slug[rel] = slug
        file_to_slug.setdefault(p.name, slug)

    raw_pages: list[dict[str, Any]] = []

    for path in md_files:
        rel = path.relative_to(docs_dir).as_posix()
        raw = path.read_text(encoding="utf-8")
        meta, body = parse_frontmatter(raw)
        slug = file_to_slug[rel]
        title = str(meta.get("title") or slug.replace("-", " ").title())
        section = str(meta.get("section") or "Documentation")
        description = str(meta.get("description") or "")
        order = int(meta.get("order", 999))
        visible_body = strip_ci_blocks_for_html(body)
        rendered_html, toc = render_markdown(visible_body, slug, file_to_slug, rel)
        search_text = strip_markdown_for_search(visible_body)
        raw_pages.append(
            {
                "slug": slug,
                "filename": rel,
                "title": title,
                "section": section,
                "description": description,
                "order": order,
                "html": rendered_html,
                "toc": toc,
                "search": search_text,
            }
        )

    raw_pages.sort(key=lambda p: (p["order"], p["filename"]))
    return raw_pages


def check_docs(docs_dir: Path) -> int:
    md_files = discover_md_files(docs_dir)
    if not md_files:
        print(f"ERROR: No Markdown files found in {docs_dir}", file=sys.stderr)
        return 1

    all_rel = {p.relative_to(docs_dir).as_posix() for p in md_files}
    errors: list[str] = []
    seen_cells: dict[str, str] = {}
    seen_slugs: dict[str, str] = {}
    headings_by_rel: dict[str, set[str]] = {}
    shell_count = 0
    cell_count = 0
    tag_counts: dict[str, int] = {}

    # Pre-collect unique slugs and heading IDs for anchor validation.
    for path in md_files:
        rel = path.relative_to(docs_dir).as_posix()
        slug = page_slug_from_filename(path.name)
        if slug in seen_slugs:
            errors.append(f"{rel}: duplicate page slug '{slug}' (conflicts with {seen_slugs[slug]})")
        else:
            seen_slugs[slug] = rel
        raw = path.read_text(encoding="utf-8")
        _, body = parse_frontmatter(raw)
        ids: set[str] = set()
        seen_h: dict[str, int] = {}
        in_fence = False
        for ln in strip_ci_blocks_for_html(body).splitlines():
            if in_fence:
                if ln.startswith("```"):
                    in_fence = False
                continue
            if FENCE_RE.match(ln):
                in_fence = True
                continue
            hm = HEADING_RE.match(ln)
            if hm:
                base = slugify(hm.group(2).strip())
                cnt = seen_h.get(base, 0)
                seen_h[base] = cnt + 1
                ids.add(base if cnt == 0 else f"{base}-{cnt + 1}")
        headings_by_rel[rel] = ids

    for path in md_files:
        rel = path.relative_to(docs_dir).as_posix()
        raw = path.read_text(encoding="utf-8")
        _, body = parse_frontmatter(raw)
        lines = body.splitlines()

        # Verify Runme v3 frontmatter is declared on every page.
        fm_match = re.match(r"^---\n(.*?)\n---\n", raw.replace("\r\n", "\n"), re.DOTALL)
        fm_text = fm_match.group(1) if fm_match else ""
        if not re.search(r"^runme:\s*$", fm_text, re.MULTILINE) or not re.search(
            r"^\s+version:\s*v3\s*$", fm_text, re.MULTILINE
        ):
            errors.append(f"{rel}: missing required Runme v3 frontmatter (runme:\\n  version: v3)")

        # Reject unquoted ': ' inside YAML scalar values (breaks Runme's YAML parser).
        for fm_lineno, fm_line in enumerate(fm_text.splitlines(), start=2):
            if not fm_line.strip() or fm_line.lstrip().startswith("#"):
                continue
            if ": " in fm_line:
                val = fm_line.partition(": ")[2].strip()
                is_quoted = (
                    (len(val) >= 2 and val[0] == '"' and val[-1] == '"')
                    or (len(val) >= 2 and val[0] == "'" and val[-1] == "'")
                )
                if ": " in val and not is_quoted:
                    errors.append(
                        f"{rel}:{fm_lineno}: unquoted ': ' in YAML frontmatter value (wrap in quotes)"
                    )

        # Forbidden term scan (skip external URLs on each line)
        for lineno, line in enumerate(raw.splitlines(), start=1):
            scrubbed = re.sub(r"https?://\S+", "", line)
            for pattern, reason in FORBIDDEN_DOC_PATTERNS:
                if re.search(pattern, scrubbed, re.IGNORECASE):
                    errors.append(f"{rel}:{lineno}: forbidden term ({reason}): {line.strip()[:100]}")

        # Internal .md link and #anchor validation
        for m in MD_LINK_RE.finditer(body):
            url = m.group(1).strip()
            if url.startswith(("http://", "https://", "mailto:", "#")):
                continue
            path_part, _, frag = url.partition("#")
            if not path_part.endswith(".md"):
                continue
            resolved = (path.parent / path_part).resolve()
            try:
                norm = resolved.relative_to(docs_dir.resolve()).as_posix()
            except ValueError:
                errors.append(f"{rel}: broken internal link outside docs/: {url}")
                continue
            if norm not in all_rel:
                errors.append(f"{rel}: broken internal link: {url} (resolved to {norm})")
            elif frag and slugify(frag) not in headings_by_rel.get(norm, set()):
                errors.append(f"{rel}: broken anchor fragment '#{frag}' in link {url}")

        # Code block & Runme annotation checks
        page_tags: set[str] = set()
        i = 0
        n = len(lines)
        while i < n:
            fm = FENCE_RE.match(lines[i])
            if not fm:
                i += 1
                continue
            lang = (fm.group(1) or "").lower()
            attrs = parse_fence_attrs(fm.group(2))
            cell_name = str(attrs.get("name") or "").strip()
            tags = parse_tags(attrs)
            code_lines: list[str] = []
            start_line = i + 1
            i += 1
            while i < n and not lines[i].startswith("```"):
                code_lines.append(lines[i])
                i += 1
            if i < n:
                i += 1
            code_text = "\n".join(code_lines)

            if cell_name:
                cell_count += 1
                if cell_name in seen_cells:
                    errors.append(
                        f"{rel}:{start_line}: duplicate Runme cell name '{cell_name}' "
                        f"(already defined in {seen_cells[cell_name]})"
                    )
                else:
                    seen_cells[cell_name] = rel
                if str(attrs.get("interactive", "")).lower() == "true" and (
                    str(attrs.get("excludeFromRunAll", "")).lower() != "true"
                ):
                    errors.append(
                        f"{rel}:{start_line}: interactive cell '{cell_name}' must set excludeFromRunAll=\"true\""
                    )
                for t in tags:
                    page_tags.add(t)
                    tag_counts[t] = tag_counts.get(t, 0) + 1

            if lang in ("bash", "sh") and code_text.strip():
                shell_count += 1
                with tempfile.NamedTemporaryFile("w", suffix=".sh", delete=False) as tf:
                    tf.write(code_text + "\n")
                    tf_path = Path(tf.name)
                try:
                    proc = subprocess.run(
                        ["bash", "-n", str(tf_path)],
                        capture_output=True,
                        text=True,
                        check=False,
                    )
                    if proc.returncode != 0:
                        msg = (proc.stderr or proc.stdout).strip().replace(str(tf_path), f"{rel}:{start_line}")
                        errors.append(f"{rel}:{start_line}: bash -n failed: {msg}")
                finally:
                    tf_path.unlink(missing_ok=True)
                joined_cmds = re.sub(r"\\\n[ \t]*", " ", code_text)
                for cmd_line in joined_cmds.splitlines():
                    stripped_cmd = cmd_line.strip()
                    if (
                        re.match(r"^podman\s+run\b", stripped_cmd)
                        and re.search(
                            r"<<-?\s*['\"]?[A-Za-z_][A-Za-z0-9_]*['\"]?\s*$",
                            stripped_cmd,
                        )
                        and not re.search(
                            r"(?:^|\s)(?:--interactive(?:=true)?|-[a-zA-Z]*i[a-zA-Z]*)(?=\s|$)",
                            stripped_cmd,
                        )
                    ):
                        errors.append(
                            f"{rel}:{start_line}: 'podman run' with heredoc stdin requires '-i' / '--interactive'"
                        )
                if re.search(r"\bpython3?\s+-\s*<<", joined_cmds) and "@triton.jit" in code_text:
                    errors.append(
                        f"{rel}:{start_line}: '@triton.jit' cannot run from 'python3 - <<' stdin; write to a .py file first"
                    )

        # Every Hero Workload page (workloads/01-*.md .. 99-*.md, excluding 00-*) must have ci + gpu-smoke cells
        if re.match(r"^workloads/(?!00-)\d{2}-.*\.md$", rel):
            if "ci" not in page_tags:
                errors.append(f"{rel}: missing required Runme cell tagged 'ci'")
            if "gpu-smoke" not in page_tags:
                errors.append(f"{rel}: missing required Runme cell tagged 'gpu-smoke'")

    if errors:
        print(f"Docs validation FAILED ({len(errors)} issue(s)):", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    tag_summary = ", ".join(f"{k}={v}" for k, v in sorted(tag_counts.items()))
    print(
        f"Docs validation OK: {len(md_files)} pages, {shell_count} shell blocks (bash -n), "
        f"{cell_count} named Runme cells ({tag_summary})"
    )
    return 0


HTML_TEMPLATE = r"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
<title>NVIDIA DGX Documentation — Project Bluefin</title>
<style>
  :root {
    --ifm-font-family-base: "Inter", system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Oxygen, Ubuntu, Cantarell, sans-serif;
    --ifm-font-family-monospace: "JetBrains Mono", ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, "Liberation Mono", monospace;

    /* Bluefin + Infima Light Mode (from projectbluefin/documentation) */
    --ifm-color-primary: #4a69bd;
    --ifm-color-primary-dark: #3f5aa4;
    --ifm-color-primary-darker: #364d8d;
    --ifm-color-primary-darkest: #2c4075;
    --ifm-color-primary-light: #5c7bd1;
    --ifm-color-primary-lighter: #708ee3;
    --ifm-color-primary-lightest: #89a3f0;

    --ifm-background-color: #ffffff;
    --ifm-background-surface-color: #ffffff;
    --ifm-navbar-background-color: #ffffff;
    --ifm-navbar-shadow: 0 1px 2px 0 rgba(0, 0, 0, 0.1);
    --ifm-navbar-height: 60px;
    --ifm-sidebar-width: 300px;
    --ifm-toc-width: 240px;

    --ifm-font-color-base: #1c1e21;
    --ifm-font-color-body: #374151;
    --ifm-font-color-secondary: #606770;
    --ifm-heading-color: #1c1e21;
    --ifm-toc-border-color: #dadde1;
    --ifm-color-emphasis-100: #f5f6f7;
    --ifm-color-emphasis-200: #ebedf0;
    --ifm-color-emphasis-300: #dadde1;
    --ifm-color-emphasis-600: #606770;
    --ifm-color-emphasis-700: #444950;
    --ifm-menu-color: #606770;
    --ifm-menu-color-background-active: rgba(0, 0, 0, 0.05);
    --ifm-menu-color-background-hover: rgba(0, 0, 0, 0.04);
    --ifm-breadcrumb-item-background-active: rgba(0, 0, 0, 0.05);
    --ifm-table-stripe-background: rgba(0, 0, 0, 0.03);

    /* Prism GitHub Light */
    --ifm-code-background: #f6f8fa;
    --ifm-code-border: #dadde1;
    --ifm-code-header: #eef1f4;
    --ifm-code-color: #24292e;
    --ifm-code-muted: #57606a;
    --ifm-inline-code-bg: #f6f8fa;
    --ifm-inline-code-border: rgba(0, 0, 0, 0.08);

    /* Infima Light Admonitions */
    --admon-note-bg: #f5f6f7;
    --admon-note-border: #4a69bd;
    --admon-note-title: #2c4075;
    --admon-info-bg: #eef9fd;
    --admon-info-border: #4cb3d4;
    --admon-info-title: #193c47;
    --admon-tip-bg: #e6f6e6;
    --admon-tip-border: #009400;
    --admon-tip-title: #003100;
    --admon-warn-bg: #fff8e6;
    --admon-warn-border: #e6a700;
    --admon-warn-title: #4d3800;
    --admon-caution-bg: #ffebec;
    --admon-caution-border: #e13238;
    --admon-caution-title: #4b1113;

    /* Footer (always dark per docusaurus.config.ts) */
    --ifm-footer-bg: #303846;
    --ifm-footer-color: #ebedf0;
    --ifm-footer-muted: #b0b8c4;

    /* Restrained NVIDIA accent on small pill only */
    --nv-green: #76b900;
    --nv-pill-text: #477000;
    --nv-pill-bg: rgba(118, 185, 0, 0.12);
    --nv-pill-border: rgba(118, 185, 0, 0.30);

    --mark-bg: rgba(74, 105, 189, 0.22);
    --search-bg: #ebedf0;
    --popover-shadow: 0 12px 32px rgba(0, 0, 0, 0.14);
  }

  @media (prefers-color-scheme: dark) {
    :root:not([data-theme="light"]) {
      --ifm-color-primary: #8a97f7;
      --ifm-color-primary-dark: #4a69bd;
      --ifm-color-primary-darker: #3f5aa4;
      --ifm-color-primary-darkest: #364d8d;
      --ifm-color-primary-light: #708ee3;
      --ifm-color-primary-lighter: #89a3f0;
      --ifm-color-primary-lightest: #a2b5fa;

      --ifm-background-color: #1b1b1d;
      --ifm-background-surface-color: #242526;
      --ifm-navbar-background-color: #242526;
      --ifm-navbar-shadow: 0 1px 2px 0 rgba(0, 0, 0, 0.35);

      --ifm-font-color-base: #e3e3e3;
      --ifm-font-color-body: #d4d7dc;
      --ifm-font-color-secondary: #a0a5ad;
      --ifm-heading-color: #f5f6f7;
      --ifm-toc-border-color: #303846;
      --ifm-color-emphasis-100: #242526;
      --ifm-color-emphasis-200: #303846;
      --ifm-color-emphasis-300: #444950;
      --ifm-color-emphasis-600: #a0a5ad;
      --ifm-color-emphasis-700: #c4c9d1;
      --ifm-menu-color: #b4b9c2;
      --ifm-menu-color-background-active: rgba(255, 255, 255, 0.06);
      --ifm-menu-color-background-hover: rgba(255, 255, 255, 0.05);
      --ifm-breadcrumb-item-background-active: rgba(255, 255, 255, 0.07);
      --ifm-table-stripe-background: rgba(255, 255, 255, 0.03);

      /* Prism Dracula Dark */
      --ifm-code-background: #282a36;
      --ifm-code-border: #383a4a;
      --ifm-code-header: #21222c;
      --ifm-code-color: #f8f8f2;
      --ifm-code-muted: #9aa0b4;
      --ifm-inline-code-bg: #2c2e38;
      --ifm-inline-code-border: rgba(255, 255, 255, 0.10);

      /* Infima Dark Admonitions */
      --admon-note-bg: #282936;
      --admon-note-border: #8a97f7;
      --admon-note-title: #e3e3e3;
      --admon-info-bg: #193c47;
      --admon-info-border: #4cb3d4;
      --admon-info-title: #eef9fd;
      --admon-tip-bg: #003100;
      --admon-tip-border: #009400;
      --admon-tip-title: #e6f6e6;
      --admon-warn-bg: #4d3800;
      --admon-warn-border: #e6a700;
      --admon-warn-title: #fff8e6;
      --admon-caution-bg: #4b1113;
      --admon-caution-border: #e13238;
      --admon-caution-title: #ffebec;

      --nv-pill-text: #a3e635;
      --nv-pill-bg: rgba(118, 185, 0, 0.15);
      --nv-pill-border: rgba(118, 185, 0, 0.35);

      --mark-bg: rgba(138, 151, 247, 0.32);
      --search-bg: #1b1b1d;
      --popover-shadow: 0 14px 36px rgba(0, 0, 0, 0.55);
    }
  }

  :root[data-theme="dark"] {
    --ifm-color-primary: #8a97f7;
    --ifm-color-primary-dark: #4a69bd;
    --ifm-color-primary-darker: #3f5aa4;
    --ifm-color-primary-darkest: #364d8d;
    --ifm-color-primary-light: #708ee3;
    --ifm-color-primary-lighter: #89a3f0;
    --ifm-color-primary-lightest: #a2b5fa;

    --ifm-background-color: #1b1b1d;
    --ifm-background-surface-color: #242526;
    --ifm-navbar-background-color: #242526;
    --ifm-navbar-shadow: 0 1px 2px 0 rgba(0, 0, 0, 0.35);

    --ifm-font-color-base: #e3e3e3;
    --ifm-font-color-body: #d4d7dc;
    --ifm-font-color-secondary: #a0a5ad;
    --ifm-heading-color: #f5f6f7;
    --ifm-toc-border-color: #303846;
    --ifm-color-emphasis-100: #242526;
    --ifm-color-emphasis-200: #303846;
    --ifm-color-emphasis-300: #444950;
    --ifm-color-emphasis-600: #a0a5ad;
    --ifm-color-emphasis-700: #c4c9d1;
    --ifm-menu-color: #b4b9c2;
    --ifm-menu-color-background-active: rgba(255, 255, 255, 0.06);
    --ifm-menu-color-background-hover: rgba(255, 255, 255, 0.05);
    --ifm-breadcrumb-item-background-active: rgba(255, 255, 255, 0.07);
    --ifm-table-stripe-background: rgba(255, 255, 255, 0.03);

    --ifm-code-background: #282a36;
    --ifm-code-border: #383a4a;
    --ifm-code-header: #21222c;
    --ifm-code-color: #f8f8f2;
    --ifm-code-muted: #9aa0b4;
    --ifm-inline-code-bg: #2c2e38;
    --ifm-inline-code-border: rgba(255, 255, 255, 0.10);

    --admon-note-bg: #282936;
    --admon-note-border: #8a97f7;
    --admon-note-title: #e3e3e3;
    --admon-info-bg: #193c47;
    --admon-info-border: #4cb3d4;
    --admon-info-title: #eef9fd;
    --admon-tip-bg: #003100;
    --admon-tip-border: #009400;
    --admon-tip-title: #e6f6e6;
    --admon-warn-bg: #4d3800;
    --admon-warn-border: #e6a700;
    --admon-warn-title: #fff8e6;
    --admon-caution-bg: #4b1113;
    --admon-caution-border: #e13238;
    --admon-caution-title: #ffebec;

    --nv-pill-text: #a3e635;
    --nv-pill-bg: rgba(118, 185, 0, 0.15);
    --nv-pill-border: rgba(118, 185, 0, 0.35);

    --mark-bg: rgba(138, 151, 247, 0.32);
    --search-bg: #1b1b1d;
    --popover-shadow: 0 14px 36px rgba(0, 0, 0, 0.55);
  }

  * { box-sizing: border-box; }

  html, body {
    margin: 0;
    padding: 0;
    background: var(--ifm-background-color);
    color: var(--ifm-font-color-base);
    font-family: var(--ifm-font-family-base);
    font-size: 16px;
    line-height: 1.65;
    -webkit-font-smoothing: antialiased;
  }

  /* Sticky Docusaurus Navbar */
  .navbar {
    position: sticky;
    top: 0;
    height: var(--ifm-navbar-height);
    background: var(--ifm-navbar-background-color);
    box-shadow: var(--ifm-navbar-shadow);
    z-index: 60;
    padding: 0 1rem;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 1rem;
  }

  .navbar__inner {
    display: flex;
    align-items: center;
    justify-content: space-between;
    width: 100%;
    gap: 1rem;
  }

  .navbar__items {
    display: flex;
    align-items: center;
    gap: 0.75rem;
    min-width: 0;
  }

  .navbar__toggle {
    display: none;
    align-items: center;
    justify-content: center;
    width: 34px;
    height: 34px;
    border: 0;
    border-radius: 6px;
    background: transparent;
    color: var(--ifm-font-color-base);
    cursor: pointer;
    padding: 0;
  }

  .navbar__toggle:hover {
    background: var(--ifm-menu-color-background-hover);
  }

  .navbar__logo {
    display: inline-flex;
    align-items: center;
    color: var(--ifm-font-color-base);
    text-decoration: none;
    line-height: 0;
    margin-right: 0.35rem;
  }

  .navbar__logo svg {
    height: 2.35rem;
    width: auto;
    display: block;
  }

  .navbar__link {
    color: var(--ifm-font-color-base);
    font-size: 0.92rem;
    font-weight: 500;
    text-decoration: none;
    padding: 0.25rem 0.5rem;
    border-radius: 6px;
    white-space: nowrap;
    transition: color 0.15s;
  }

  .navbar__link:hover {
    color: var(--ifm-color-primary);
  }

  .navbar__link--active {
    color: var(--ifm-color-primary);
    font-weight: 600;
  }

  .nv-pill {
    display: inline-flex;
    align-items: center;
    gap: 5px;
    font-size: 0.72rem;
    font-weight: 700;
    letter-spacing: 0.03em;
    padding: 2px 8px;
    border-radius: 999px;
    background: var(--nv-pill-bg);
    color: var(--nv-pill-text);
    border: 1px solid var(--nv-pill-border);
    white-space: nowrap;
  }

  .nv-pill-dot {
    width: 6px;
    height: 6px;
    border-radius: 50%;
    background: var(--nv-green);
  }

  .ver-badge {
    font-family: var(--ifm-font-family-monospace);
    font-size: 0.72rem;
    color: var(--ifm-font-color-secondary);
    margin-left: 2px;
    font-weight: 500;
  }

  /* Navbar search */
  .navbar__search {
    position: relative;
    display: flex;
    align-items: center;
  }

  .navbar__search-input {
    width: 220px;
    height: 34px;
    border-radius: 2rem;
    border: 1px solid var(--ifm-color-emphasis-300);
    background: var(--search-bg);
    color: var(--ifm-font-color-base);
    font-family: var(--ifm-font-family-base);
    font-size: 0.875rem;
    padding: 0 2.2rem 0 2rem;
    outline: none;
    transition: border-color 0.15s, width 0.2s, box-shadow 0.15s;
  }

  .navbar__search-input:focus {
    width: 280px;
    border-color: var(--ifm-color-primary);
    box-shadow: 0 0 0 2px rgba(74, 105, 189, 0.2);
  }

  .search-icon {
    position: absolute;
    left: 10px;
    width: 14px;
    height: 14px;
    color: var(--ifm-font-color-secondary);
    pointer-events: none;
  }

  .search-kbd {
    position: absolute;
    right: 10px;
    font-family: var(--ifm-font-family-monospace);
    font-size: 0.7rem;
    color: var(--ifm-font-color-secondary);
    border: 1px solid var(--ifm-color-emphasis-300);
    border-radius: 4px;
    padding: 0 5px;
    line-height: 1.45;
    pointer-events: none;
  }

  .search-popover {
    position: absolute;
    top: calc(100% + 8px);
    right: 0;
    width: min(400px, calc(100vw - 24px));
    max-height: 70vh;
    overflow-y: auto;
    background: var(--ifm-background-surface-color);
    border: 1px solid var(--ifm-color-emphasis-300);
    border-radius: 8px;
    box-shadow: var(--popover-shadow);
    padding: 8px;
    z-index: 80;
  }

  .search-count {
    font-size: 0.75rem;
    color: var(--ifm-font-color-secondary);
    padding: 4px 8px 6px;
    font-weight: 600;
  }

  .search-item {
    display: block;
    padding: 8px 10px;
    border-radius: 6px;
    text-decoration: none;
    color: var(--ifm-font-color-base);
    transition: background 0.12s;
  }

  .search-item:hover {
    background: var(--ifm-menu-color-background-hover);
  }

  .search-item-sec {
    font-size: 0.7rem;
    font-weight: 700;
    text-transform: uppercase;
    letter-spacing: 0.04em;
    color: var(--ifm-color-primary);
  }

  .search-item-title {
    font-size: 0.9rem;
    font-weight: 600;
    margin: 1px 0 2px;
  }

  .search-item-snip {
    font-size: 0.8rem;
    color: var(--ifm-font-color-secondary);
    line-height: 1.4;
  }

  mark {
    background: var(--mark-bg);
    color: inherit;
    border-radius: 2px;
    padding: 0 2px;
  }

  .theme-btn {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    width: 34px;
    height: 34px;
    border-radius: 50%;
    border: 0;
    background: transparent;
    color: var(--ifm-font-color-base);
    cursor: pointer;
    transition: background 0.15s;
  }

  .theme-btn:hover {
    background: var(--ifm-menu-color-background-hover);
  }

  /* 3-Column Docusaurus Layout */
  .doc-wrapper {
    display: flex;
    width: 100%;
    min-height: calc(100vh - var(--ifm-navbar-height));
  }

  /* Left Sidebar */
  .doc-sidebar {
    width: var(--ifm-sidebar-width);
    flex-shrink: 0;
    border-right: 1px solid var(--ifm-toc-border-color);
    background: var(--ifm-background-color);
    position: sticky;
    top: var(--ifm-navbar-height);
    height: calc(100vh - var(--ifm-navbar-height));
    overflow-y: auto;
    padding: 0.75rem 0.5rem 2rem;
  }

  .menu__group {
    margin-bottom: 0.9rem;
  }

  .menu__group-label {
    font-size: 0.75rem;
    font-weight: 700;
    text-transform: uppercase;
    letter-spacing: 0.05em;
    color: var(--ifm-font-color-secondary);
    padding: 0.35rem 0.75rem;
  }

  .menu__link {
    display: block;
    padding: 0.4rem 0.75rem;
    margin: 1px 0;
    border-radius: 0.25rem;
    color: var(--ifm-menu-color);
    text-decoration: none;
    font-size: 0.92rem;
    font-weight: 500;
    line-height: 1.35;
    transition: background 0.15s, color 0.15s;
  }

  .menu__link:hover {
    background: var(--ifm-menu-color-background-hover);
    color: var(--ifm-font-color-base);
  }

  .menu__link--active {
    background: var(--ifm-menu-color-background-active);
    color: var(--ifm-color-primary);
    font-weight: 600;
  }

  .menu__link--active:hover {
    color: var(--ifm-color-primary);
  }

  /* Main content column */
  .doc-main {
    flex: 1;
    min-width: 0;
    display: flex;
    justify-content: center;
    padding: 1.75rem 2.5rem 3.5rem;
  }

  .doc-content {
    width: 100%;
    max-width: 820px;
    min-width: 0;
  }

  /* Docusaurus Breadcrumbs */
  .breadcrumbs {
    display: flex;
    align-items: center;
    flex-wrap: wrap;
    gap: 0.35rem;
    margin: 0 0 1rem;
    padding: 0;
    list-style: none;
    font-size: 0.82rem;
    color: var(--ifm-font-color-secondary);
  }

  .breadcrumbs__link {
    display: inline-flex;
    align-items: center;
    padding: 0.2rem 0.55rem;
    border-radius: 999px;
    color: var(--ifm-font-color-secondary);
    text-decoration: none;
    transition: background 0.15s, color 0.15s;
  }

  a.breadcrumbs__link:hover {
    background: var(--ifm-breadcrumb-item-background-active);
    color: var(--ifm-color-primary);
  }

  .breadcrumbs__item--active .breadcrumbs__link {
    background: var(--ifm-breadcrumb-item-background-active);
    color: var(--ifm-color-primary);
    font-weight: 500;
  }

  .breadcrumbs__sep {
    opacity: 0.55;
    user-select: none;
  }

  /* Markdown Typography */
  .markdown h1.page-title {
    font-size: clamp(2rem, 3.2vw, 2.5rem);
    font-weight: 700;
    line-height: 1.22;
    letter-spacing: -0.02em;
    color: var(--ifm-heading-color);
    margin: 0 0 0.75rem;
  }

  .page-desc {
    font-size: 1.05rem;
    color: var(--ifm-font-color-secondary);
    margin: 0 0 1.75rem;
    padding-bottom: 1.1rem;
    border-bottom: 1px solid var(--ifm-color-emphasis-200);
    line-height: 1.55;
  }

  .markdown h2 {
    font-size: 1.5rem;
    font-weight: 700;
    line-height: 1.25;
    color: var(--ifm-heading-color);
    margin: 2rem 0 0.75rem;
    scroll-margin-top: calc(var(--ifm-navbar-height) + 18px);
  }

  .markdown h3 {
    font-size: 1.25rem;
    font-weight: 700;
    line-height: 1.3;
    color: var(--ifm-heading-color);
    margin: 1.6rem 0 0.6rem;
    scroll-margin-top: calc(var(--ifm-navbar-height) + 18px);
  }

  .markdown h4 {
    font-size: 1rem;
    font-weight: 700;
    color: var(--ifm-heading-color);
    margin: 1.25rem 0 0.45rem;
  }

  .heading-anchor {
    margin-left: 0.45rem;
    color: var(--ifm-color-primary);
    text-decoration: none;
    opacity: 0;
    font-weight: 400;
    transition: opacity 0.15s;
  }

  .markdown h2:hover .heading-anchor,
  .markdown h3:hover .heading-anchor,
  .markdown h4:hover .heading-anchor {
    opacity: 0.85;
  }

  .markdown p {
    margin: 0 0 1rem;
    color: var(--ifm-font-color-body);
  }

  .markdown a {
    color: var(--ifm-color-primary);
    text-decoration: none;
  }

  .markdown a:hover {
    text-decoration: underline;
  }

  .markdown ul, .markdown ol {
    margin: 0 0 1rem;
    padding-left: 1.5rem;
    color: var(--ifm-font-color-body);
  }

  .markdown li {
    margin-bottom: 0.28rem;
  }

  .markdown li > p {
    margin-bottom: 0.15rem;
  }

  .markdown strong {
    color: var(--ifm-heading-color);
    font-weight: 600;
  }

  .markdown hr {
    border: 0;
    border-top: 1px solid var(--ifm-color-emphasis-200);
    margin: 1.75rem 0;
  }

  .markdown blockquote {
    margin: 1.1rem 0;
    padding: 0 1rem;
    border-left: 2px solid var(--ifm-color-emphasis-300);
    color: var(--ifm-font-color-secondary);
  }

  .markdown code {
    font-family: var(--ifm-font-family-monospace);
    font-size: 90%;
    background: var(--ifm-inline-code-bg);
    border: 1px solid var(--ifm-inline-code-border);
    border-radius: 0.35rem;
    padding: 0.1rem 0.32rem;
    color: var(--ifm-code-color);
  }

  /* Prism-style Code Blocks (GitHub light / Dracula dark) */
  .code-block {
    position: relative;
    margin: 1rem 0 1.35rem;
    border-radius: 0.45rem;
    overflow: hidden;
    border: 1px solid var(--ifm-code-border);
    background: var(--ifm-code-background);
    box-shadow: 0 1px 2px 0 rgba(0, 0, 0, 0.08);
  }

  .code-header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 0.75rem;
    padding: 0.38rem 0.85rem;
    background: var(--ifm-code-header);
    border-bottom: 1px solid var(--ifm-code-border);
  }

  .code-header-left {
    display: flex;
    align-items: center;
    flex-wrap: wrap;
    gap: 0.45rem;
    min-width: 0;
  }

  .code-lang {
    font-family: var(--ifm-font-family-monospace);
    font-size: 0.72rem;
    text-transform: uppercase;
    letter-spacing: 0.05em;
    color: var(--ifm-code-muted);
    font-weight: 600;
  }

  .runme-meta {
    display: inline-flex;
    align-items: center;
    flex-wrap: wrap;
    gap: 0.3rem;
  }

  .runme-cell {
    font-family: var(--ifm-font-family-monospace);
    font-size: 0.68rem;
    color: var(--ifm-color-primary);
    background: rgba(74, 105, 189, 0.1);
    border: 1px solid rgba(74, 105, 189, 0.25);
    border-radius: 0.25rem;
    padding: 1px 6px;
  }

  .runme-tag {
    font-family: var(--ifm-font-family-monospace);
    font-size: 0.65rem;
    color: var(--nv-pill-text);
    background: var(--nv-pill-bg);
    border: 1px solid var(--nv-pill-border);
    border-radius: 0.25rem;
    padding: 1px 5px;
  }

  .copy-btn {
    border: 1px solid var(--ifm-code-border);
    background: var(--ifm-background-surface-color);
    color: var(--ifm-code-color);
    font-family: var(--ifm-font-family-base);
    font-size: 0.75rem;
    font-weight: 500;
    padding: 2px 8px;
    border-radius: 0.3rem;
    cursor: pointer;
    transition: border-color 0.15s, color 0.15s;
  }

  .copy-btn:hover {
    border-color: var(--ifm-color-primary);
    color: var(--ifm-color-primary);
  }

  .copy-btn.copied {
    border-color: #009400;
    color: #009400;
  }

  :root[data-theme="dark"] .copy-btn.copied {
    border-color: #4ade80;
    color: #4ade80;
  }

  .code-block pre {
    margin: 0;
    padding: 0.95rem 3.5rem 0.95rem 1rem;
    overflow-x: auto;
    line-height: 1.5;
  }

  .code-block code {
    background: transparent;
    border: 0;
    padding: 0;
    font-size: 0.875rem;
    color: var(--ifm-code-color);
  }

  /* Infima Tables */
  .table-wrap {
    margin: 1rem 0 1.35rem;
    overflow-x: auto;
  }

  table {
    width: 100%;
    border-collapse: collapse;
    font-size: 0.92rem;
    line-height: 1.5;
  }

  th, td {
    border: 1px solid var(--ifm-color-emphasis-300);
    padding: 0.6rem 0.85rem;
    text-align: left;
    vertical-align: top;
  }

  thead tr {
    background: var(--ifm-color-emphasis-100);
  }

  th {
    font-weight: 700;
    color: var(--ifm-heading-color);
  }

  tbody tr:nth-child(2n) {
    background: var(--ifm-table-stripe-background);
  }

  /* Infima Admonitions */
  .callout {
    margin: 1.15rem 0;
    padding: 0.9rem 1.1rem;
    border-radius: 0.45rem;
    border-left: 5px solid var(--admon-note-border);
    background: var(--admon-note-bg);
    box-shadow: 0 1px 2px 0 rgba(0, 0, 0, 0.06);
  }

  .callout-title {
    font-size: 0.8rem;
    font-weight: 700;
    text-transform: uppercase;
    letter-spacing: 0.04em;
    margin-bottom: 0.35rem;
    color: var(--admon-note-title);
  }

  .callout-body p {
    margin-bottom: 0.45rem;
    color: var(--ifm-font-color-base);
  }

  .callout-body p:last-child {
    margin-bottom: 0;
  }

  .callout-info { border-left-color: var(--admon-info-border); background: var(--admon-info-bg); }
  .callout-info .callout-title { color: var(--admon-info-title); }
  .callout-tip { border-left-color: var(--admon-tip-border); background: var(--admon-tip-bg); }
  .callout-tip .callout-title { color: var(--admon-tip-title); }
  .callout-warning { border-left-color: var(--admon-warn-border); background: var(--admon-warn-bg); }
  .callout-warning .callout-title { color: var(--admon-warn-title); }
  .callout-caution { border-left-color: var(--admon-caution-border); background: var(--admon-caution-bg); }
  .callout-caution .callout-title { color: var(--admon-caution-title); }

  /* Infima Pagination Nav */
  .pager {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 1rem;
    margin-top: 2.75rem;
    padding-top: 1.5rem;
    border-top: 1px solid var(--ifm-color-emphasis-200);
  }

  .pager-card {
    display: flex;
    flex-direction: column;
    padding: 0.95rem 1.1rem;
    border: 1px solid var(--ifm-color-emphasis-300);
    border-radius: 0.45rem;
    text-decoration: none;
    transition: border-color 0.2s;
  }

  .pager-card:hover {
    border-color: var(--ifm-color-primary);
    text-decoration: none;
  }

  .pager-card.next {
    text-align: right;
  }

  .pager-label {
    font-size: 0.82rem;
    font-weight: 500;
    color: var(--ifm-font-color-secondary);
    margin-bottom: 0.2rem;
  }

  .pager-title {
    font-size: 1rem;
    font-weight: 700;
    color: var(--ifm-color-primary);
  }

  .pager-card.prev .pager-title::before { content: "\00AB\00A0"; }
  .pager-card.next .pager-title::after { content: "\00A0\00BB"; }

  /* Right TOC */
  .doc-toc {
    width: var(--ifm-toc-width);
    flex-shrink: 0;
    padding: 1.75rem 1.1rem 2rem 0.5rem;
    position: sticky;
    top: var(--ifm-navbar-height);
    height: calc(100vh - var(--ifm-navbar-height));
    overflow-y: auto;
  }

  .toc-list {
    border-left: 1px solid var(--ifm-toc-border-color);
    padding-left: 0.85rem;
  }

  .toc-link {
    display: block;
    font-size: 0.8rem;
    line-height: 1.45;
    padding: 0.28rem 0;
    color: var(--ifm-font-color-secondary);
    text-decoration: none;
    transition: color 0.15s;
  }

  .toc-link.h3 {
    padding-left: 0.75rem;
  }

  .toc-link:hover,
  .toc-link.active {
    color: var(--ifm-color-primary);
  }

  .toc-link.active {
    font-weight: 600;
  }

  /* Dark Docusaurus Footer */
  .footer {
    background: var(--ifm-footer-bg);
    color: var(--ifm-footer-color);
    padding: 2.25rem 1.5rem 2rem;
    font-size: 0.88rem;
  }

  .footer__inner {
    max-width: 1180px;
    margin: 0 auto;
    text-align: center;
  }

  .footer__links {
    display: flex;
    flex-wrap: wrap;
    justify-content: center;
    gap: 0.5rem 1.5rem;
    margin-bottom: 1rem;
  }

  .footer__links a {
    color: var(--ifm-footer-color);
    text-decoration: none;
  }

  .footer__links a:hover {
    color: #8a97f7;
    text-decoration: underline;
  }

  .footer__copyright {
    color: var(--ifm-footer-muted);
    font-size: 0.84rem;
  }

  /* Mobile Backdrop */
  .backdrop {
    display: none;
    position: fixed;
    inset: 0;
    background: rgba(0, 0, 0, 0.55);
    z-index: 65;
  }

  @media (max-width: 1200px) {
    .doc-toc { display: none; }
    .doc-main { padding: 1.75rem 2rem 3rem; }
  }

  @media (max-width: 996px) {
    .navbar__toggle { display: inline-flex; }
    .navbar__link--ext, .ver-badge { display: none; }
    .doc-sidebar {
      position: fixed;
      top: 0;
      left: 0;
      bottom: 0;
      height: 100vh;
      z-index: 70;
      transform: translateX(-100%);
      transition: transform 0.2s ease;
      box-shadow: var(--popover-shadow);
    }
    .doc-sidebar.open { transform: translateX(0); }
    .backdrop.open { display: block; }
    .doc-main { padding: 1.5rem 1.25rem 2.75rem; }
  }

  @media (max-width: 640px) {
    .nv-pill, .navbar__link--active { display: none; }
    .navbar__search-input { width: 150px; }
    .navbar__search-input:focus { width: 185px; }
    .search-kbd { display: none; }
    .pager { grid-template-columns: 1fr; }
    .pager-card.next { text-align: left; }
  }

  @media print {
    .navbar, .doc-sidebar, .doc-toc, .copy-btn, .pager, .footer { display: none !important; }
    .doc-main { padding: 0 !important; }
    body { background: #fff; color: #000; }
  }
</style>
</head>
<body>

<header class="navbar" role="banner">
  <div class="navbar__inner">
    <div class="navbar__items">
      <button type="button" class="navbar__toggle" id="menuToggle" aria-label="Toggle navigation sidebar">
        <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M4 6h16M4 12h16M4 18h16"/></svg>
      </button>
      <a href="#overview" class="navbar__logo" aria-label="Project Bluefin">__WORDMARK_SVG__</a>
      <a href="#overview" class="navbar__link navbar__link--active">NVIDIA Documentation</a>
      <span class="nv-pill"><span class="nv-pill-dot"></span>NVIDIA DGX<span class="ver-badge" id="versionBadge"></span></span>
    </div>

    <div class="navbar__items">
      <div class="navbar__search" id="searchContainer">
        <svg class="search-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><circle cx="11" cy="11" r="7"/><path d="M21 21l-4.35-4.35"/></svg>
        <input type="search" id="searchInput" class="navbar__search-input" placeholder="Search" autocomplete="off" aria-label="Search documentation">
        <span class="search-kbd">/</span>
        <div class="search-popover" id="searchResults" hidden></div>
      </div>
      <a href="https://docs.projectbluefin.io" class="navbar__link navbar__link--ext" target="_blank" rel="noopener noreferrer">Bluefin Docs</a>
      <button type="button" class="theme-btn" id="themeToggle" title="Switch between dark and light mode" aria-label="Switch between dark and light mode"></button>
    </div>
  </div>
</header>

<div class="backdrop" id="backdrop"></div>

<div class="doc-wrapper">
  <aside class="doc-sidebar" id="sidebar" aria-label="Documentation sidebar">
    <nav id="navScroll"></nav>
  </aside>

  <main class="doc-main" id="main">
    <article class="doc-content markdown" id="article"></article>
  </main>

  <aside class="doc-toc" id="toc" aria-label="On this page"></aside>
</div>

<footer class="footer">
  <div class="footer__inner">
    <div class="footer__links">
      <a href="https://projectbluefin.io" target="_blank" rel="noopener noreferrer">Project Bluefin</a>
      <a href="https://docs.projectbluefin.io" target="_blank" rel="noopener noreferrer">Bluefin Documentation</a>
      <a href="https://docs.nvidia.com/baseos/dgx-os-8-user-guide/" target="_blank" rel="noopener noreferrer">NVIDIA DGX OS 8 User Guide</a>
      <a href="https://catalog.ngc.nvidia.com/" target="_blank" rel="noopener noreferrer">NGC Catalog</a>
    </div>
    <div class="footer__copyright">Copyright &copy; 2026 Project Bluefin and Universal Blue</div>
  </div>
</footer>

<script id="docs-data" type="application/json">__DOCS_JSON__</script>
<script>
(function () {
  "use strict";

  var payload = JSON.parse(document.getElementById("docs-data").textContent);
  var pages = payload.pages || [];
  var version = payload.version || "dev";
  var bySlug = {};
  pages.forEach(function (p) { bySlug[p.slug] = p; });

  var verEl = document.getElementById("versionBadge");
  if (verEl) verEl.textContent = " · " + version;

  var navScroll = document.getElementById("navScroll");
  var searchContainer = document.getElementById("searchContainer");
  var searchResults = document.getElementById("searchResults");
  var searchInput = document.getElementById("searchInput");
  var article = document.getElementById("article");
  var toc = document.getElementById("toc");
  var sidebar = document.getElementById("sidebar");
  var backdrop = document.getElementById("backdrop");
  var themeToggle = document.getElementById("themeToggle");

  var SUN_ICON = '<svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M6.34 17.66l-1.41 1.41M19.07 4.93l-1.41 1.41"/></svg>';
  var MOON_ICON = '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z"/></svg>';

  // Theme handling (guarded for file:// origins)
  function getStoredTheme() {
    try { return window.localStorage.getItem("dgx-docs-theme"); } catch (e) { return null; }
  }
  function setStoredTheme(t) {
    try { window.localStorage.setItem("dgx-docs-theme", t); } catch (e) {}
  }
  function currentTheme() {
    var attr = document.documentElement.getAttribute("data-theme");
    if (attr === "dark" || attr === "light") return attr;
    return window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
  }
  function renderThemeIcon() {
    themeToggle.innerHTML = currentTheme() === "dark" ? SUN_ICON : MOON_ICON;
  }
  function applyTheme(t) {
    if (t === "dark" || t === "light") {
      document.documentElement.setAttribute("data-theme", t);
    }
    renderThemeIcon();
  }
  themeToggle.addEventListener("click", function () {
    var next = currentTheme() === "dark" ? "light" : "dark";
    applyTheme(next);
    setStoredTheme(next);
  });
  applyTheme(getStoredTheme());

  // Mobile drawer
  function setDrawer(open) {
    sidebar.classList.toggle("open", open);
    backdrop.classList.toggle("open", open);
  }
  document.getElementById("menuToggle").addEventListener("click", function () {
    setDrawer(!sidebar.classList.contains("open"));
  });
  backdrop.addEventListener("click", function () { setDrawer(false); });

  // Build grouped sidebar nav
  function buildNav(activeSlug) {
    var groups = [];
    var groupMap = {};
    pages.forEach(function (p) {
      if (!groupMap[p.section]) {
        groupMap[p.section] = { label: p.section, items: [] };
        groups.push(groupMap[p.section]);
      }
      groupMap[p.section].items.push(p);
    });
    navScroll.innerHTML = "";
    groups.forEach(function (g) {
      var wrap = document.createElement("div");
      wrap.className = "menu__group";
      var label = document.createElement("div");
      label.className = "menu__group-label";
      label.textContent = g.label;
      wrap.appendChild(label);
      g.items.forEach(function (p) {
        var a = document.createElement("a");
        a.className = "menu__link" + (p.slug === activeSlug ? " menu__link--active" : "");
        a.href = "#" + p.slug;
        a.textContent = p.title;
        a.addEventListener("click", function () { setDrawer(false); });
        wrap.appendChild(a);
      });
      navScroll.appendChild(wrap);
    });
  }

  function escapeHtml(s) {
    return String(s)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function highlightText(text, query) {
    var safe = escapeHtml(text);
    if (!query) return safe;
    var q = query.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    return safe.replace(new RegExp("(" + q + ")", "ig"), "<mark>$1</mark>");
  }

  function makeSnippet(text, query) {
    var idx = text.toLowerCase().indexOf(query.toLowerCase());
    if (idx === -1) return escapeHtml(text.slice(0, 120)) + (text.length > 120 ? "..." : "");
    var start = Math.max(0, idx - 42);
    var end = Math.min(text.length, idx + query.length + 78);
    var prefix = start > 0 ? "..." : "";
    var suffix = end < text.length ? "..." : "";
    return prefix + highlightText(text.slice(start, end), query) + suffix;
  }

  function runSearch(rawQuery) {
    var q = rawQuery.trim();
    if (!q) {
      searchResults.hidden = true;
      searchResults.innerHTML = "";
      return;
    }
    var ql = q.toLowerCase();
    var hits = [];
    pages.forEach(function (p) {
      var titleHit = p.title.toLowerCase().indexOf(ql) !== -1;
      var descHit = p.description.toLowerCase().indexOf(ql) !== -1;
      var bodyHit = p.search.toLowerCase().indexOf(ql) !== -1;
      var headingHit = (p.toc || []).find(function (t) {
        return t.text.toLowerCase().indexOf(ql) !== -1;
      });
      if (titleHit || descHit || bodyHit || headingHit) {
        var score = (titleHit ? 10 : 0) + (headingHit ? 5 : 0) + (descHit ? 3 : 0) + (bodyHit ? 1 : 0);
        hits.push({ page: p, heading: headingHit, score: score });
      }
    });
    hits.sort(function (a, b) { return b.score - a.score; });

    searchResults.hidden = false;
    if (!hits.length) {
      searchResults.innerHTML = '<div class="search-count">No results for "' + escapeHtml(q) + '".</div>';
      return;
    }
    var htmlStr = '<div class="search-count">' + hits.length + " result" + (hits.length === 1 ? "" : "s") + "</div>";
    hits.forEach(function (h) {
      var href = "#" + h.page.slug + (h.heading ? "/" + h.heading.id : "");
      var snipSource = h.heading ? h.heading.text + " — " + h.page.description : h.page.search;
      htmlStr +=
        '<a class="search-item" href="' + escapeHtml(href) + '">' +
        '<div class="search-item-sec">' + escapeHtml(h.page.section) + "</div>" +
        '<div class="search-item-title">' + highlightText(h.page.title, q) + "</div>" +
        '<div class="search-item-snip">' + makeSnippet(snipSource, q) + "</div>" +
        "</a>";
    });
    searchResults.innerHTML = htmlStr;
    Array.prototype.forEach.call(searchResults.querySelectorAll("a"), function (a) {
      a.addEventListener("click", function () {
        searchInput.value = "";
        runSearch("");
        setDrawer(false);
      });
    });
  }

  searchInput.addEventListener("input", function (e) { runSearch(e.target.value); });
  searchInput.addEventListener("focus", function (e) { if (e.target.value.trim()) runSearch(e.target.value); });

  document.addEventListener("click", function (e) {
    if (!searchContainer.contains(e.target)) {
      searchResults.hidden = true;
    }
  });

  document.addEventListener("keydown", function (e) {
    if (e.key === "/" && document.activeElement !== searchInput && !e.ctrlKey && !e.metaKey && !e.altKey) {
      e.preventDefault();
      searchInput.focus();
    } else if (e.key === "Escape") {
      searchResults.hidden = true;
      if (searchInput.value) {
        searchInput.value = "";
      }
      searchInput.blur();
      setDrawer(false);
    }
  });

  // Clipboard helper with textarea fallback for file:// origins
  function copyText(text, btn) {
    function markCopied() {
      var lbl = btn.querySelector(".copy-label");
      btn.classList.add("copied");
      if (lbl) lbl.textContent = "Copied";
      window.setTimeout(function () {
        btn.classList.remove("copied");
        if (lbl) lbl.textContent = "Copy";
      }, 1500);
    }
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(markCopied).catch(function () {
        fallbackCopy(text, markCopied);
      });
    } else {
      fallbackCopy(text, markCopied);
    }
  }

  function fallbackCopy(text, cb) {
    var ta = document.createElement("textarea");
    ta.value = text;
    ta.setAttribute("readonly", "");
    ta.style.position = "fixed";
    ta.style.opacity = "0";
    document.body.appendChild(ta);
    ta.select();
    try {
      document.execCommand("copy");
      cb();
    } catch (e) {}
    document.body.removeChild(ta);
  }

  function wireCopyButtons() {
    Array.prototype.forEach.call(article.querySelectorAll(".copy-btn"), function (btn) {
      btn.addEventListener("click", function () {
        var block = btn.closest(".code-block");
        var code = block ? block.querySelector("code") : null;
        if (code) copyText(code.textContent || "", btn);
      });
    });
  }

  var activeObserver = null;
  function renderToc(page) {
    if (activeObserver) {
      activeObserver.disconnect();
      activeObserver = null;
    }
    if (!page.toc || !page.toc.length) {
      toc.innerHTML = "";
      return;
    }
    var out = '<div class="toc-list">';
    page.toc.forEach(function (item) {
      var cls = "toc-link" + (item.level === 3 ? " h3" : "");
      out +=
        '<a class="' + cls + '" data-id="' + escapeHtml(item.id) + '" href="#' +
        escapeHtml(page.slug + "/" + item.id) + '">' + escapeHtml(item.text) + "</a>";
    });
    out += "</div>";
    toc.innerHTML = out;

    if ("IntersectionObserver" in window) {
      var links = {};
      Array.prototype.forEach.call(toc.querySelectorAll(".toc-link"), function (a) {
        links[a.getAttribute("data-id")] = a;
      });
      activeObserver = new IntersectionObserver(function (entries) {
        entries.forEach(function (entry) {
          if (entry.isIntersecting) {
            Object.keys(links).forEach(function (k) { links[k].classList.remove("active"); });
            var active = links[entry.target.id];
            if (active) active.classList.add("active");
          }
        });
      }, { rootMargin: "-10% 0px -75% 0px" });
      page.toc.forEach(function (item) {
        var el = document.getElementById(item.id);
        if (el) activeObserver.observe(el);
      });
    }
  }

  function renderPage(slug, anchor) {
    var page = bySlug[slug] || pages[0];
    if (!page) return;
    var idx = pages.indexOf(page);
    var prev = idx > 0 ? pages[idx - 1] : null;
    var next = idx < pages.length - 1 ? pages[idx + 1] : null;

    buildNav(page.slug);
    document.title = page.title + " — NVIDIA DGX Docs (Project Bluefin)";

    var breadcrumbs =
      '<nav aria-label="Breadcrumbs"><ul class="breadcrumbs">' +
      '<li><a class="breadcrumbs__link" href="#overview">Home</a></li>' +
      '<li class="breadcrumbs__sep">&rsaquo;</li>' +
      '<li><span class="breadcrumbs__link">' + escapeHtml(page.section) + '</span></li>' +
      '<li class="breadcrumbs__sep">&rsaquo;</li>' +
      '<li class="breadcrumbs__item--active"><span class="breadcrumbs__link">' + escapeHtml(page.title) + '</span></li>' +
      '</ul></nav>';

    var pagerHtml = '<nav class="pager" aria-label="Docs pages navigation">';
    if (prev) {
      pagerHtml +=
        '<a class="pager-card prev" href="#' + escapeHtml(prev.slug) + '">' +
        '<span class="pager-label">Previous</span>' +
        '<span class="pager-title">' + escapeHtml(prev.title) + "</span></a>";
    } else {
      pagerHtml += "<div></div>";
    }
    if (next) {
      pagerHtml +=
        '<a class="pager-card next" href="#' + escapeHtml(next.slug) + '">' +
        '<span class="pager-label">Next</span>' +
        '<span class="pager-title">' + escapeHtml(next.title) + "</span></a>";
    } else {
      pagerHtml += "<div></div>";
    }
    pagerHtml += "</nav>";

    article.innerHTML =
      breadcrumbs +
      '<h1 class="page-title">' + escapeHtml(page.title) + "</h1>" +
      (page.description ? '<p class="page-desc">' + escapeHtml(page.description) + "</p>" : "") +
      page.html +
      pagerHtml;

    wireCopyButtons();
    renderToc(page);

    if (anchor) {
      var target = document.getElementById(anchor);
      if (target) {
        target.scrollIntoView({ behavior: "smooth", block: "start" });
        return;
      }
    }
    window.scrollTo({ top: 0, behavior: "auto" });
  }

  function route() {
    var raw = (window.location.hash || "").replace(/^#/, "");
    var parts = raw.split("/");
    var slug = parts[0] || (pages[0] ? pages[0].slug : "");
    var anchor = parts.slice(1).join("/");
    renderPage(slug, anchor);
  }

  window.addEventListener("hashchange", route);
  route();
})();
</script>
</body>
</html>
"""


def build_html(docs_dir: Path, version: str) -> str:
    pages = load_pages(docs_dir)
    payload = {"version": version, "pages": pages}
    # Prevent accidental </script> termination inside embedded JSON.
    data_json = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).replace(
        "</", "<\\/"
    )
    wordmark_path = docs_dir / "assets" / "bluefin-wordmark.svg"
    if wordmark_path.is_file():
        wordmark_svg = wordmark_path.read_text(encoding="utf-8").strip()
    else:
        wordmark_svg = '<span class="brand-title">Project Bluefin</span>'
    return (
        HTML_TEMPLATE.replace("__DOCS_JSON__", data_json).replace(
            "__WORDMARK_SVG__", wordmark_svg
        )
    )


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--docs-dir",
        type=Path,
        default=ROOT / "docs",
        help="Directory containing ordered Markdown files (default: docs)",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=None,
        help="Output path for the single self-contained HTML file",
    )
    parser.add_argument(
        "--version",
        default="",
        help="Version string to display (defaults to contents of VERSION file)",
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="Validate links, Runme cell names/tags, bash syntax, and forbidden terms",
    )
    args = parser.parse_args(argv)

    if args.check:
        rc = check_docs(args.docs_dir)
        if rc != 0:
            return rc
        if args.output is None:
            return 0

    if args.output is None:
        parser.error("--output is required unless --check is used")

    version = args.version.strip()
    if not version:
        version_file = ROOT / "VERSION"
        if version_file.is_file():
            version = version_file.read_text(encoding="utf-8").strip()
        else:
            version = "dev"

    rendered = build_html(args.docs_dir, version)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(rendered, encoding="utf-8")
    size_kb = args.output.stat().st_size / 1024.0
    print(f"Built {args.output} ({size_kb:.1f} KiB)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
