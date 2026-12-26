#!/usr/bin/env python3
"""Generate docs/api.html from every published package's pkg.generated.mbti and the
`///` doc comments in its sources, and refresh data-src counters in docs/*.html.

The output is deterministic: running the script twice produces identical bytes, and
CI checks `git diff --exit-code` after regenerating.
"""

from __future__ import annotations

import html
import re
import sys
from pathlib import Path
from typing import Dict, List, Optional, Tuple

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
SRC = ROOT / "src"

SECTIONS = ["Values", "Errors", "Types and methods", "Type aliases", "Traits"]

DECL_FN = re.compile(
    r"^\s*pub(?:\([a-z]+\))?\s+(?:async\s+)?fn(?:\[[^\]]+\])?\s+([A-Za-z0-9_]+(?:::[A-Za-z0-9_]+)?)"
)
DECL_TYPE = re.compile(
    r"^\s*(?:pub(?:\([a-z]+\))?\s+)?(?:struct|enum|suberror|typealias|trait)\s+([A-Za-z0-9_]+)"
)
DECL_IMPL = re.compile(r"^\s*pub\s+impl\s+(.+?)\s+for\s+([A-Za-z0-9_]+)")
FIELD = re.compile(r"^\s*([a-z_][A-Za-z0-9_]*)\s*:\s*(.+?)\s*$")
VARIANT = re.compile(r"^\s*([A-Z][A-Za-z0-9_]*)(?:\(.*)?,?\s*$")
BLOCK_OPEN = re.compile(
    r"^\s*pub(?:\([a-z]+\))?\s+(?:struct|enum|suberror|trait)\s+([A-Za-z0-9_]+)"
)


def slug(text: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")


def inline_markdown(text: str) -> str:
    escaped = html.escape(text)
    escaped = re.sub(r"`([^`]+)`", r"<code>\1</code>", escaped)
    return escaped


def render_doc(text: Optional[str]) -> str:
    if not text or not text.strip():
        return '<p><span class="none">No description.</span></p>'
    paragraphs = [p.strip() for p in re.split(r"\n\s*\n", text.strip()) if p.strip()]
    out = []
    for p in paragraphs:
        lines = [line.strip() for line in p.splitlines() if line.strip()]
        joined = " ".join(lines)
        # Preserve simple fenced blocks if a doc comment ever carries one.
        out.append(f"<p>{inline_markdown(joined)}</p>")
    return "".join(out)


def package_description(pkg_dir: Path) -> str:
    pkg = pkg_dir / "moon.pkg"
    if not pkg.exists():
        return ""
    lines = []
    for raw in pkg.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if line.startswith("//"):
            text = line[2:].strip()
            if text.startswith("http"):
                continue
            if text:
                lines.append(text)
        elif line.startswith("import") or line.startswith("pkgtype") or line.startswith("supported_targets") or line.startswith("options"):
            break
    return " ".join(lines).strip()


def collect_docs(pkg_dir: Path) -> Tuple[Dict[str, str], Dict[str, str]]:
    """Return (item docs, member docs) keyed by declaration or `Type.member`."""
    item_docs: Dict[str, str] = {}
    member_docs: Dict[str, str] = {}
    files = sorted(
        p
        for p in pkg_dir.glob("*.mbt")
        if not p.name.endswith("_test.mbt") and not p.name.endswith("_wbtest.mbt")
    )
    for path in files:
        lines = path.read_text(encoding="utf-8").splitlines()
        pending: List[str] = []
        current_type: Optional[str] = None
        brace_depth = 0
        for raw in lines:
            stripped = raw.strip()
            if stripped.startswith("///"):
                if stripped == "///|":
                    continue
                text = stripped[3:]
                if text.startswith(" "):
                    text = text[1:]
                pending.append(text)
                continue
            if stripped == "" or stripped.startswith("#"):
                continue
            if current_type is not None:
                # Inside a struct/enum body: only attach docs to fields/variants.
                if brace_depth > 0:
                    m_field = FIELD.match(raw)
                    if m_field and not stripped.startswith("//"):
                        if pending:
                            member_docs[f"{current_type}.{m_field.group(1)}"] = "\n".join(pending)
                        pending = []
                    else:
                        m_var = VARIANT.match(raw)
                        if m_var and not stripped.startswith("//"):
                            if pending:
                                member_docs[f"{current_type}.{m_var.group(1)}"] = "\n".join(pending)
                            pending = []
                        elif stripped.startswith("//") or stripped.startswith("///"):
                            pass
                        else:
                            pending = []
                    brace_depth += raw.count("{") - raw.count("}")
                    if brace_depth <= 0:
                        current_type = None
                        brace_depth = 0
                    continue
            # Top-level declarations.
            doc_text = "\n".join(pending) if pending else ""
            m_fn = DECL_FN.match(raw)
            m_type = DECL_TYPE.match(raw)
            m_impl = DECL_IMPL.match(raw)
            matched = False
            if m_type:
                key = m_type.group(1)
                if doc_text:
                    item_docs[key] = doc_text
                matched = True
                if BLOCK_OPEN.match(raw) and "{" in raw:
                    current_type = key
                    brace_depth = raw.count("{") - raw.count("}")
                    if brace_depth <= 0:
                        current_type = None
            elif m_fn:
                key = m_fn.group(1)
                if doc_text:
                    item_docs[key] = doc_text
                matched = True
            elif m_impl:
                trait = re.sub(r"\s+", " ", m_impl.group(1).strip())
                key = f"impl {trait} for {m_impl.group(2)}"
                if doc_text:
                    item_docs[key] = doc_text
                matched = True
            if matched or stripped.startswith(("pub ", "fn ", "test ", "async ", "let ", "const ", "impl ", "priv ")):
                pending = []
    return item_docs, member_docs


def parse_mbti(pkg_dir: Path) -> List[Dict[str, object]]:
    mbti_path = pkg_dir / "pkg.generated.mbti"
    text = mbti_path.read_text(encoding="utf-8")
    lines = text.splitlines()
    pkg_name = ""
    for line in lines:
        if line.startswith("package "):
            pkg_name = line.split('"')[1]
            break

    sections: Dict[str, List[List[str]]] = {name: [] for name in SECTIONS}
    current_section: Optional[str] = None
    current: Optional[List[str]] = None
    depth = 0
    for raw in lines:
        stripped = raw.strip()
        if raw.startswith("package ") or raw.startswith("import {") or raw.startswith("// Generated"):
            continue
        if raw.startswith("// "):
            header = raw[3:].strip()
            if header in sections:
                if current is not None:
                    sections[current_section].append(current)  # type: ignore[index]
                    current = None
                current_section = header
                depth = 0
                continue
        if current_section is None:
            continue
        if stripped == "":
            continue
        if stripped == "}" and depth == 0:
            # End of import block before first section; ignore.
            continue
        if depth == 0 and (raw.startswith("pub") or raw.startswith("#") or raw.startswith("type ")):
            if current is not None:
                sections[current_section].append(current)  # type: ignore[index]
            current = [raw]
            depth = raw.count("{") - raw.count("}")
        elif current is not None:
            current.append(raw)
            depth += raw.count("{") - raw.count("}")
            if depth <= 0 and "{" in "\n".join(current):
                # Item is complete; keep it until the next item starts.
                depth = 0
    if current is not None and current_section is not None:
        sections[current_section].append(current)

    items: List[Dict[str, object]] = []
    for section in SECTIONS:
        for block in sections[section]:
            decl_lines = [l for l in block if not l.startswith("#")]
            if not decl_lines:
                continue
            decl = decl_lines[0].strip()
            kind = "fn"
            name = ""
            m = re.match(r"pub(?:\([a-z]+\))?\s+struct\s+([A-Za-z0-9_]+)", decl)
            m_type = re.match(r"type\s+([A-Za-z0-9_]+)", decl)
            m_enum = re.match(r"pub(?:\([a-z]+\))?\s+enum\s+([A-Za-z0-9_]+)", decl)
            m_err = re.match(r"pub(?:\([a-z]+\))?\s+suberror\s+([A-Za-z0-9_]+)", decl)
            m_trait = re.match(r"pub(?:\([a-z]+\))?\s+trait\s+([A-Za-z0-9_]+)", decl)
            m_fn = re.match(
                r"pub(?:\([a-z]+\))?\s+fn(?:\[[^\]]+\])?\s+([A-Za-z0-9_]+(?:::[A-Za-z0-9_]+)?)", decl
            )
            m_impl = re.match(r"pub\s+impl\s+(.+)$", decl)
            members: List[Tuple[str, str]] = []
            if m:
                kind, name = "struct", m.group(1)
            elif m_type:
                kind, name = "struct", m_type.group(1)
            elif m_enum:
                kind, name = "enum", m_enum.group(1)
            elif m_err:
                kind, name = "error", m_err.group(1)
            elif m_trait:
                kind, name = "trait", m_trait.group(1)
            elif m_fn:
                kind, name = "fn", m_fn.group(1)
            elif m_impl:
                kind, name = "impl", m_impl.group(1).strip()
            else:
                kind, name = "item", decl
            if kind in ("struct", "enum", "error"):
                for line in decl_lines[1:]:
                    s = line.strip()
                    if s in ("}", "") or s.startswith("//"):
                        continue
                    if kind == "struct":
                        fm = re.match(r"([a-z_][A-Za-z0-9_]*)\s*:\s*(.+?),?\s*$", s)
                        if fm:
                            members.append((fm.group(1), fm.group(2).rstrip(",")))
                    else:
                        vm = re.match(r"([A-Z][A-Za-z0-9_]*)(\(.*\))?,?\s*$", s)
                        if vm:
                            members.append((vm.group(1), (vm.group(2) or "").lstrip(",")))
            items.append(
                {
                    "section": section,
                    "kind": kind,
                    "name": name,
                    "signature": "\n".join(l.rstrip() for l in block).strip("\n"),
                    "members": members,
                }
            )
    return [
        {
            "package": pkg_name,
            "dir": pkg_dir,
            "items": items,
        }
    ]


def doc_key(item: Dict[str, object]) -> str:
    kind = item["kind"]
    name = str(item["name"])
    if kind == "impl":
        return f"impl {name}"
    return name


def render_api(packages: List[Dict[str, object]], version: str) -> Tuple[str, int]:
    item_total = 0
    total_by_kind: Dict[str, int] = {"struct": 0, "enum": 0, "error": 0, "trait": 0, "fn": 0, "impl": 0, "item": 0}
    pkg_blocks: List[str] = []
    side_blocks: List[str] = []
    for pidx, pkg in enumerate(packages, start=1):
        pkg_name = str(pkg["package"])
        pkg_dir: Path = pkg["dir"]  # type: ignore[assignment]
        items: List[Dict[str, object]] = pkg["items"]  # type: ignore[assignment]
        item_docs, member_docs = collect_docs(pkg_dir)
        pkg_anchor = slug(pkg_name)
        pkg_short = pkg_name.replace("moonbitstack/", "")
        count = len(items)
        item_total += count
        for item in items:
            total_by_kind[item["kind"]] = total_by_kind.get(item["kind"], 0) + 1
        desc = package_description(pkg_dir)
        # Group by mbti section while preserving order.
        section_order = [s for s in SECTIONS if any(i["section"] == s for i in items)]
        body_parts: List[str] = []
        side_items: List[str] = []
        if count == 0:
            body_parts.append(
                '<div class="api-list"><p class="api-empty">Executable package with no published declarations.</p></div>\n'
            )
        for section in section_order:
            section_items = [i for i in items if i["section"] == section]
            if not section_items:
                continue
            body_parts.append(
                f'<div class="api-section-label">{html.escape(section)}</div>\n<div class="api-list">\n'
            )
            for item in section_items:
                kind = str(item["kind"])
                name = str(item["name"])
                sig = str(item["signature"])
                anchor = f"{pkg_anchor}-{slug(name)}"
                doc_text = item_docs.get(doc_key(item))
                kind_class = {
                    "struct": "k-type",
                    "enum": "k-type",
                    "error": "k-err",
                    "trait": "k-type",
                    "fn": "k-fn",
                    "impl": "k-impl",
                    "item": "k-type",
                }.get(kind, "k-type")
                kind_label = {
                    "struct": "struct",
                    "enum": "enum",
                    "error": "error",
                    "trait": "trait",
                    "fn": "fn",
                    "impl": "impl",
                    "item": "item",
                }.get(kind, kind)
                display_name = name if kind != "impl" else f"impl {name}"
                members_html = ""
                if item["members"]:
                    rows = []
                    for mname, mtype in item["members"]:  # type: ignore[misc]
                        mdoc = member_docs.get(f"{name}.{mname}")
                        type_text = f" {html.escape(mtype)}" if mtype else ""
                        rows.append(
                            '<div class="api-member">'
                            f'<code>{html.escape(mname)}{type_text}</code>'
                            f'<span>{inline_markdown(mdoc) if mdoc else ""}</span>'
                            "</div>"
                        )
                    members_html = '<div class="api-members">' + "".join(rows) + "</div>"
                search = f"{pkg_name} {name} {sig} {doc_text or ''}".replace('"', "&quot;")
                body_parts.append(
                    f'<article class="api-item" id="{anchor}" data-search="{html.escape(search)}">'
                    '<div class="api-item-head">'
                    f'<span class="api-kind {kind_class}">{kind_label}</span>'
                    f'<span class="api-anchor">#{anchor}</span>'
                    "</div>"
                    f'<pre class="api-sig scroll"><code>{html.escape(sig)}</code></pre>'
                    f'<div class="api-doc">{render_doc(doc_text)}{members_html}</div>'
                    "</article>\n"
                )
                side_items.append(
                    f'<a href="#{anchor}">{html.escape(display_name)}</a>'
                )
            body_parts.append("</div>\n")
        pkg_blocks.append(
            f'<section class="api-package" id="{pkg_anchor}">\n'
            '<header class="pkg-head">'
            f'<span class="pkg-index">{pidx:02d}</span>'
            f'<h2>{html.escape(pkg_name)}</h2>'
            f'<span class="pkg-source">{count} items</span>'
            "</header>\n"
            + (f"<p>{inline_markdown(desc)}</p>\n" if desc else "")
            + "<!--PACKAGE_BODY-->"
            + "BODY_TOKEN_" + str(pidx)
            + "</section>\n"
        )
        side_blocks.append(
            f'<a class="pkg-link" href="#{pkg_anchor}">{html.escape(pkg_short)}<span>{count}</span></a>\n'
        )
        if side_items:
            side_blocks.append(
                f'<div class="side-group"><span class="micro">{html.escape(pkg_short)}</span>'
                + "".join(side_items)
                + "</div>\n"
            )
        pkg["_body"] = "".join(body_parts)
        pkg["_anchor"] = pkg_anchor
    # Splice package bodies.
    for pidx, pkg in enumerate(packages, start=1):
        body = str(pkg["_body"])
        pkg_blocks[pidx - 1] = pkg_blocks[pidx - 1].replace(
            "<!--PACKAGE_BODY-->" + "BODY_TOKEN_" + str(pidx), body
        )
    sections_html = "".join(pkg_blocks)
    sidebar_html = "".join(side_blocks)

    kind_summary = []
    for kind, label in [
        ("struct", "structs"),
        ("enum", "enums"),
        ("error", "errors"),
        ("trait", "traits"),
        ("fn", "functions"),
        ("impl", "impls"),
    ]:
        if total_by_kind.get(kind):
            kind_summary.append(f"<b>{total_by_kind[kind]}</b> {label}")
    meta_html = " · ".join(kind_summary)

    return api_page(
        sections_html=sections_html,
        sidebar_html=sidebar_html,
        item_total=item_total,
        meta_html=meta_html,
        package_total=len(packages),
        version=version,
    ), item_total


def api_page(
    sections_html: str,
    sidebar_html: str,
    item_total: int,
    meta_html: str,
    package_total: int,
    version: str,
) -> str:
    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>API reference — mooncli</title>
<meta name="description" content="Every public type, function, method, value and impl in mooncli, generated from the package interfaces and source doc comments.">
<meta name="theme-color" content="#eaf0ef" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#050d14" media="(prefers-color-scheme: dark)">
<link rel="icon" href="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 128 128'%3E%3Cpath d='M42 26 C64 36 82 48 94 64 C82 80 64 92 42 102' fill='none' stroke='%23ffc93c' stroke-width='16' stroke-linecap='round' stroke-linejoin='round' transform='translate(-10,-8)'/%3E%3Cpath d='M42 26 C64 36 82 48 94 64 C82 80 64 92 42 102' fill='none' stroke='%23ff4d5e' stroke-width='16' stroke-linecap='round' stroke-linejoin='round' transform='translate(7,5)'/%3E%3Cpath d='M42 26 C64 36 82 48 94 64 C82 80 64 92 42 102' fill='none' stroke='%232d6bff' stroke-width='16' stroke-linecap='round' stroke-linejoin='round' transform='translate(-2,7)'/%3E%3Cpath d='M42 26 C64 36 82 48 94 64 C82 80 64 92 42 102' fill='none' stroke='%2317140f' stroke-width='16' stroke-linecap='round' stroke-linejoin='round'/%3E%3Cpath d='M76 108 H106' fill='none' stroke='%2317140f' stroke-width='11' stroke-linecap='round'/%3E%3C/svg%3E">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Archivo:wght@400;500;600;700;800;900&family=DM+Mono:wght@400;500&family=IBM+Plex+Mono:wght@400;500;600&family=Sora:wght@300;400;500;600;700&display=swap">
<link rel="stylesheet" href="assets/site.css">
<script src="assets/theme-boot.js"></script>
<script src="assets/site.js" defer></script>
</head>
<body>
<header class="site-head" id="siteHead">
  <div class="head-shell">
    <a class="brand" href="./index.html" aria-label="mooncli home">
      <svg class="brand-mark" viewBox="0 0 128 128" aria-hidden="true">
        <path class="mark-g1" d="M42 26 C64 36 82 48 94 64 C82 80 64 92 42 102" transform="translate(-10,-8)"/>
        <path class="mark-g2" d="M42 26 C64 36 82 48 94 64 C82 80 64 92 42 102" transform="translate(7,5)"/>
        <path class="mark-g3" d="M42 26 C64 36 82 48 94 64 C82 80 64 92 42 102" transform="translate(-2,7)"/>
        <path class="mark-front" d="M42 26 C64 36 82 48 94 64 C82 80 64 92 42 102"/>
        <path class="mark-cursor" d="M76 108 H106"/>
      </svg>
      <span class="brand-text"><span class="brand-name">mooncli</span><span class="brand-sub"><span class="only-day">Kit MCLI-04 · snap-fit command parts</span><span class="only-night">Zero-I/O · four sheets · one result</span></span></span>
    </a>
    <nav class="site-nav" aria-label="Site">
      <a class="nav-key" href="./index.html"><span class="nav-no">01</span>Home</a>
      <a class="nav-key" href="./guide.html"><span class="nav-no">02</span>Guide</a>
      <a class="nav-key is-current" href="./api.html" aria-current="page"><span class="nav-no">03</span>API</a>
      <a class="nav-key" href="./playground.html"><span class="nav-no">04</span>Patchbay</a>
    </nav>
    <div class="head-tools">
      <span class="skin-note"><i></i><span class="only-day">DAY · KIT</span><span class="only-night">NIGHT · LIGHT TABLE</span></span>
      <a class="tool-key gh-link" href="https://github.com/moonbitstack/mooncli" aria-label="GitHub repository" title="GitHub repository">
        <svg viewBox="0 0 16 16" fill="currentColor" aria-hidden="true"><path d="M8 0C3.58 0 0 3.58 0 8c0 3.54 2.29 6.53 5.47 7.59.4.07.55-.17.55-.38 0-.19-.01-.82-.01-1.49-2.01.37-2.53-.49-2.69-.94-.09-.23-.48-.94-.82-1.13-.28-.15-.68-.52-.01-.53.63-.01 1.08.58 1.23.82.72 1.21 1.87.87 2.33.66.07-.52.28-.87.51-1.07-1.78-.2-3.64-.89-3.64-3.95 0-.87.31-1.59.82-2.15-.08-.2-.36-1.02.08-2.12 0 0 .67-.21 2.2.82.64-.18 1.32-.27 2-.27s1.36.09 2 .27c1.53-1.04 2.2-.82 2.2-.82.44 1.1.16 1.92.08 2.12.51.56.82 1.27.82 2.15 0 3.07-1.87 3.75-3.65 3.95.29.25.54.73.54 1.48 0 1.07-.01 1.93-.01 2.2 0 .21.15.46.55.38A8.01 8.01 0 0 0 16 8c0-4.42-3.58-8-8-8Z"/></svg>
      </a>
      <button class="tool-key" id="themeOpen" type="button" aria-expanded="false" aria-controls="themeDrawer" aria-label="Display panel">
        <span class="led" aria-hidden="true"></span><span class="theme-readout">AUTO</span>
      </button>
    </div>
  </div>
  <div class="theme-drawer" id="themeDrawer" hidden>
    <div class="drawer-inner">
      <div class="drawer-top"><span class="micro">DISPLAY MODE</span><span class="drawer-skin"><span class="only-day">DAY · MODEL KIT</span><span class="only-night">NIGHT · LIGHT TABLE</span></span></div>
      <div class="mode-switch" role="group" aria-label="Display mode">
        <button type="button" class="mode-key" data-mode="system">AUTO</button>
        <button type="button" class="mode-key" data-mode="light">DAY</button>
        <button type="button" class="mode-key" data-mode="dark">NIGHT</button>
        <button type="button" class="mode-key" data-mode="scheduled">SCHED</button>
      </div>
      <div class="drawer-block">
        <label class="micro" for="tzInput">IANA TIME ZONE · SCHED USES 07:00–19:00</label>
        <input class="field" id="tzInput" type="text" list="tzList" autocomplete="off" spellcheck="false" placeholder="Asia/Tokyo">
        <datalist id="tzList">
          <option value="UTC"></option>
          <option value="Asia/Tokyo"></option>
          <option value="Asia/Shanghai"></option>
          <option value="Europe/London"></option>
          <option value="Europe/Berlin"></option>
          <option value="America/New_York"></option>
          <option value="America/Los_Angeles"></option>
        </datalist>
        <span class="tz-msg" id="tzMsg" role="status"></span>
      </div>
    </div>
  </div>
</header>

<main>
<div class="page api-layout">
  <aside class="api-side panel" aria-label="API navigation">
    <div class="side-filter">
      <label class="micro" for="apiFilter">FILTER ITEMS</label>
      <input class="field" id="apiFilter" type="search" placeholder="Filter by name…" autocomplete="off" spellcheck="false">
      <div class="side-count-line"><span class="micro"><span id="apiCount" data-total="{item_total}">{item_total}</span> items</span><span class="micro side-skin"><span class="only-day">MASTER SHEET</span><span class="only-night">LIGHT TABLE</span></span></div>
    </div>
    <nav aria-label="Packages">
      {sidebar_html}
    </nav>
  </aside>

  <div class="api-main">
    <header class="api-mast">
      <p class="eyebrow"><span class="eyebrow-tag"><span class="only-day">Index</span><span class="only-night">Sheet index</span></span><span class="only-day">Reference · generated from mbti and doc comments</span><span class="only-night">Reference · generated from interfaces and doc comments</span></p>
      <h1><span class="only-day">Every part,<br>listed.</span><span class="only-night">Every name,<br>on the table.</span></h1>
      <p>This page is generated from each package's <code>pkg.generated.mbti</code> and the <code>///</code> comments above the declarations. Every public type, function, method, value, error, and impl emitted by the compiler appears below.</p>
      <div class="api-meta-row">
        <span class="meta-chip">version <b data-src="version">{version}</b></span>
        <span class="meta-chip"><b>{package_total}</b> packages</span>
        <span class="meta-chip"><b>{item_total}</b> public items</span>
        <span class="meta-chip">{meta_html}</span>
      </div>
    </header>

    {sections_html}
    <p class="api-empty" id="apiEmpty" hidden>No public item matches that filter.</p>
  </div>
</div>
</main>

<footer class="site-foot">
  <div class="foot-shell">
    <div class="foot-brand">
      <a class="brand" href="./index.html" aria-label="mooncli home">
        <svg class="brand-mark" viewBox="0 0 128 128" aria-hidden="true">
          <path class="mark-g1" d="M42 26 C64 36 82 48 94 64 C82 80 64 92 42 102" transform="translate(-10,-8)"/>
          <path class="mark-g2" d="M42 26 C64 36 82 48 94 64 C82 80 64 92 42 102" transform="translate(7,5)"/>
          <path class="mark-g3" d="M42 26 C64 36 82 48 94 64 C82 80 64 92 42 102" transform="translate(-2,7)"/>
          <path class="mark-front" d="M42 26 C64 36 82 48 94 64 C82 80 64 92 42 102"/>
          <path class="mark-cursor" d="M76 108 H106"/>
        </svg>
        <span class="brand-text"><span class="brand-name">mooncli</span><span class="brand-sub">specs · layers · shells</span></span>
      </a>
      <p class="foot-note">Zero-I/O command-line specifications, a strict four-layer resolution order, and four shell completion encoders for MoonBit.</p>
    </div>
    <nav class="foot-links" aria-label="Footer">
      <a href="./index.html">Home</a>
      <a href="./guide.html">Guide</a>
      <a href="./api.html">API</a>
      <a href="./playground.html">Patchbay</a>
      <a href="https://mooncakes.io/docs/moonbitstack/mooncli">mooncakes</a>
      <a class="foot-gh" href="https://github.com/moonbitstack/mooncli">GitHub ↗</a>
    </nav>
    <div class="foot-meta">
      <span>Apache-2.0 · moonbitstack/mooncli · v<span data-src="version">{version}</span></span>
      <span>Back to the repository on GitHub: <a class="foot-gh" href="https://github.com/moonbitstack/mooncli">github.com/moonbitstack/mooncli</a></span>
    </div>
  </div>
</footer>
</body>
</html>
"""


def refresh_data_src(values: Dict[str, str]) -> None:
    pattern = re.compile(
        r'(<([A-Za-z][A-Za-z0-9]*)\b[^>]*\bdata-src="([^"]+)"[^>]*>)(.*?)(</\2>)',
        re.S,
    )

    def repl(match: re.Match) -> str:
        key = match.group(3)
        if key not in values:
            return match.group(0)
        return f"{match.group(1)}{values[key]}{match.group(5)}"

    for page in sorted(DOCS.glob("*.html")):
        if page.name == "api.html":
            continue
        text = page.read_text(encoding="utf-8")
        new = pattern.sub(repl, text)
        if new != text:
            page.write_text(new, encoding="utf-8", newline="\n")


def main() -> int:
    packages: List[Dict[str, object]] = []
    mbti_files = sorted(
        p
        for p in SRC.rglob("pkg.generated.mbti")
        if "examples" not in p.relative_to(SRC).parts
    )
    for mbti in mbti_files:
        packages.extend(parse_mbti(mbti.parent))
    if not packages:
        print("gen_api: no packages found", file=sys.stderr)
        return 1

    mod_text = (ROOT / "moon.mod").read_text(encoding="utf-8")
    m_ver = re.search(r'^version\s*=\s*"([^"]+)"', mod_text, re.M)
    version = m_ver.group(1) if m_ver else "0.0.0"

    api_html, item_total = render_api(packages, version)
    (DOCS / "api.html").write_text(api_html, encoding="utf-8", newline="\n")

    spec_text = (SRC / "spec.mbt").read_text(encoding="utf-8")
    complete_text = (SRC / "complete.mbt").read_text(encoding="utf-8")
    m_layer = re.search(r"enum Layer\s*\{(.*?)\}", spec_text, re.S)
    layers = len([l for l in m_layer.group(1).splitlines() if l.strip() and not l.strip().startswith(("//", "///", "#"))]) if m_layer else 0
    m_shell = re.search(r"enum Shell\s*\{(.*?)\}", complete_text, re.S)
    shells = len([l for l in m_shell.group(1).splitlines() if l.strip() and not l.strip().startswith(("//", "///", "#"))]) if m_shell else 0
    refresh_data_src(
        {
            "version": version,
            "layers": str(layers),
            "shells": str(shells),
            "packages": str(len(packages)),
            "api_items": str(item_total),
        }
    )
    print(
        f"gen_api: wrote docs/api.html ({len(packages)} packages, {item_total} items, "
        f"version {version}, {layers} layers, {shells} shells)"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
