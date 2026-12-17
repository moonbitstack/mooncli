#!/usr/bin/env python3
"""Static checks for the mooncli documentation site.

Verifies the five-piece layout, the generated API coverage, the shared CSS
contract (scrollbars, selection, ligatures, motion), local links, English-only
pages, the logo wiring, and the built browser engine.
"""

from __future__ import annotations

import html
import re
import sys
from pathlib import Path
from typing import Dict, List

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
REPO_URL = "https://github.com/moonbitstack/mooncli"
PAGES = ["index.html", "guide.html", "api.html", "playground.html"]
CJK = re.compile(r"[\u3000-\u303f\u3400-\u4dbf\u4e00-\u9fff\uff00-\uffef]")

failures: List[str] = []
checks = 0


def check(condition: bool, message: str) -> None:
    global checks
    checks += 1
    if not condition:
        failures.append(message)


def read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def strip_css_comments(css: str) -> str:
    return re.sub(r"/\*.*?\*/", "", css, flags=re.S)


def css_blocks(css: str) -> List[str]:
    return re.findall(r"\{([^{}]*)\}", css)


def remove_at_supports_not_scrollbars(css: str) -> str:
    marker = "@supports not selector(::-webkit-scrollbar)"
    idx = 0
    while True:
        start = css.find(marker, idx)
        if start < 0:
            return css
        brace = css.find("{", start)
        if brace < 0:
            return css
        depth = 0
        end = brace
        while end < len(css):
            if css[end] == "{":
                depth += 1
            elif css[end] == "}":
                depth -= 1
                if depth == 0:
                    end += 1
                    break
            end += 1
        css = css[:start] + css[end:]
        idx = start


def main() -> int:
    global checks
    # 1. Required files.
    required = [
        "docs/index.html",
        "docs/guide.html",
        "docs/api.html",
        "docs/playground.html",
        "docs/assets/logo.svg",
        "docs/assets/site.css",
        "docs/assets/site.js",
        "docs/assets/playground.js",
        "docs/skills/mooncli/SKILL.md",
        "README.md",
        ".github/workflows/docs.yml",
        "scripts/gen_api.py",
        "scripts/check_snippets.py",
        "scripts/check_site.py",
    ]
    for rel in required:
        check((ROOT / rel).is_file(), f"missing required file: {rel}")

    # 2. Pages: language, metadata, chrome, links, English-only.
    for name in PAGES:
        path = DOCS / name
        if not path.exists():
            continue
        text = path.read_text(encoding="utf-8")
        check(text.startswith("<!doctype html>"), f"{name}: missing doctype")
        check('<html lang="en">' in text, f"{name}: must declare lang=en")
        check("<title>" in text, f"{name}: missing title")
        check('name="description"' in text, f"{name}: missing meta description")
        check('name="viewport"' in text, f"{name}: missing viewport")
        check('rel="stylesheet" href="assets/site.css"' in text, f"{name}: missing shared stylesheet")
        check('src="assets/site.js"' in text, f"{name}: missing shared script")
        icon = re.search(r'<link rel="icon" href="([^"]+)"', text)
        check(icon is not None, f"{name}: missing favicon")
        if icon:
            href = html.unescape(icon.group(1))
            check(href.startswith("data:image/svg+xml"), f"{name}: favicon must be an SVG data URI")
            check("xmlns='http://www.w3.org/2000/svg'" in href, f"{name}: favicon data URI needs single-quoted xmlns")
        header = re.search(r"<header class=\"rack-head\">.*?</header>", text, re.S)
        footer = re.search(r"<footer class=\"rack-foot\">.*?</footer>", text, re.S)
        check(header is not None and REPO_URL in header.group(0), f"{name}: header lacks GitHub repository link")
        check(footer is not None and REPO_URL in footer.group(0), f"{name}: footer lacks GitHub repository link")
        check(text.count(REPO_URL) >= 2, f"{name}: expected repository links at top and bottom")
        for target in ("index.html", "guide.html", "api.html", "playground.html", "https://mooncakes.io/docs/moonbitstack/mooncli"):
            check(target in text, f"{name}: missing navigation target {target}")
        check("themeDrawer" in text and 'data-mode="scheduled"' in text, f"{name}: missing four-state theme panel")
        check('id="tzInput"' in text, f"{name}: missing IANA timezone field")
        check("CHANGE-ME" not in text and "{{" not in text, f"{name}: placeholder residue")
        check(not CJK.search(text), f"{name}: contains non-English CJK characters")
        # Local links resolve.
        for attr in re.findall(r'(?<![\w-])(?:href|src)="([^"]+)"', text):
            value = html.unescape(attr)
            if value.startswith(("http://", "https://", "data:", "mailto:", "#")):
                continue
            clean = value.split("#", 1)[0].split("?", 1)[0]
            if not clean:
                continue
            check((DOCS / clean).exists(), f"{name}: broken local reference {value}")

    # 3. index page wiring.
    index = read("docs/index.html")
    check('class="hero-svg"' in index or "hero-svg" in index, "index.html: missing hero artwork")
    check('href="./playground.html"' in index, "index.html: missing patchbay link")
    check('data-src="layers"' in index and 'data-src="shells"' in index and 'data-src="packages"' in index, "index.html: missing data-src counters")
    check('data-src="version"' in index, "index.html: missing data-src version")
    check("logo" not in index.lower() or "brand-mark" in index, "index.html: missing brand mark")

    # 4. guide structure: eight steps, code blocks, outputs.
    guide = read("docs/guide.html")
    steps = re.findall(r'<article class="step" id="([^"]+)"', guide)
    check(len(steps) == 8, f"guide.html: expected 8 steps, found {len(steps)}")
    mbt_blocks = re.findall(r"<pre\b[^>]*data-lang=\"mbt\"", guide)
    check(len(mbt_blocks) >= 7, f"guide.html: expected at least 7 MoonBit blocks, found {len(mbt_blocks)}")
    outputs = re.findall(r'class="output-block"', guide)
    check(len(outputs) >= 7, f"guide.html: expected real output panels, found {len(outputs)}")
    check('id="helpOutput"' in guide or "Version outcome: 0.1.0" in guide, "guide.html: missing help output")

    # 5. playground wiring.
    play = read("docs/playground.html")
    check('src="assets/playground.js"' in play and 'type="module"' in play, "playground.html: module glue missing")
    for elem_id in ("cliLine", "envText", "configText", "resolvedList", "diagStatus", "diagBody", "errorBody", "treeRoot", "completionCode", "engineBadge", "engineWarning"):
        check(f'id="{elem_id}"' in play, f"playground.html: missing element #{elem_id}")
    for shell in ("bash", "zsh", "fish", "pwsh"):
        check(f'data-shell="{shell}"' in play, f"playground.html: missing shell tab {shell}")
    check('data-copy="#completionCode"' in play, "playground.html: missing completion copy key")
    check(len(re.findall(r'class="layer-slot"', play)) == 4, "playground.html: expected four layer slots")
    check(play.count('class="sample-key"') >= 5, "playground.html: expected sample command keys")

    # 6. API coverage against mbti.
    api = read("docs/api.html")
    mbti_decls: List[str] = []
    for mbti in sorted((ROOT / "src").rglob("pkg.generated.mbti")):
        if "examples" in mbti.relative_to(ROOT / "src").parts:
            continue
        for line in mbti.read_text(encoding="utf-8").splitlines():
            m = re.match(r"pub(?:\([a-z]+\))?\s+(?:struct|enum|suberror)\s+([A-Za-z0-9_]+)", line)
            if m:
                mbti_decls.append(m.group(1))
                continue
            m = re.match(r"pub fn\s+([A-Za-z0-9_]+(?:::[A-Za-z0-9_]+)?)", line)
            if m:
                mbti_decls.append(m.group(1))
                continue
            m = re.match(r"pub impl\s+(.+)$", line)
            if m:
                mbti_decls.append("impl " + m.group(1).strip())
    api_items = len(re.findall(r'class="api-item"', api))
    check(api_items >= len(mbti_decls), f"api.html: {api_items} items < {len(mbti_decls)} public declarations")
    api_text = html.unescape(api)
    for decl in mbti_decls:
        check(decl in api_text, f"api.html: public item missing from reference: {decl}")
    check('id="apiFilter"' in api, "api.html: missing filter field")
    check('class="api-kind' in api, "api.html: missing item kind chips")
    check("No description." not in api, "api.html: public item without documentation")

    # 7. CSS contract.
    css = strip_css_comments(read("docs/assets/site.css"))
    check(re.search(r"html\s*,\s*body\s*\{[^}]*user-select:\s*none", css, re.S) is not None, "site.css: html/body must disable selection")
    check(re.search(r"pre\s*,\s*code\s*,\s*input\s*,\s*textarea\s*\{[^}]*user-select:\s*text", css, re.S) is not None, "site.css: editable/code elements must allow selection")
    check("font-variant-ligatures: no-contextual" in css, "site.css: missing no-contextual ligature rule")
    check("prefers-reduced-motion: reduce" in css, "site.css: missing reduced-motion block")
    check("@supports not selector(::-webkit-scrollbar)" in css, "site.css: missing standard scrollbar fallback gate")
    outside = remove_at_supports_not_scrollbars(css)
    check("scrollbar-width" not in outside, "site.css: scrollbar-width outside the @supports not gate")
    check("scrollbar-color" not in outside, "site.css: scrollbar-color outside the @supports not gate")
    check("::-webkit-scrollbar" in css, "site.css: missing custom webkit scrollbars")
    check("::-webkit-scrollbar-thumb" in outside, "site.css: missing custom scrollbar thumb")
    for block in css_blocks(css):
        has_side = re.search(r"border-(?:left|top)\s*:", block)
        radius = re.search(r"border-radius\s*:\s*([^;]+)", block)
        if has_side and radius:
            value = radius.group(1).strip()
            if value not in ("0", "0px", "0 0", "0px 0px"):
                failures.append("site.css: single-side border combined with rounded corners: " + block.strip()[:80])
                checks += 1
    check("user-drag: none" in css, "site.css: missing drag guard CSS")
    check("display: none !important" in css, "site.css: hidden attribute fallback missing")
    check("@media (max-width:" in css, "site.css: missing narrow-width media queries")

    # 8. JS guards and theme logic.
    js = read("docs/assets/site.js")
    check("Ctrl" in js or "ctrlKey" in js, "site.js: missing Ctrl+A guard")
    check("metaKey" in js and "preventDefault" in js, "site.js: missing selection interception")
    check("dragstart" in js, "site.js: missing dragstart guard")
    check("sessionStorage" in js and "localStorage" not in js, "site.js: theme/timezone must use sessionStorage only")
    check("scheduled" in js and "hourCycle" in js, "site.js: scheduled theme mode missing timezone hour logic")
    check("at-top" in js, "site.js: missing top-of-page scrollbar state")
    pjs = read("docs/assets/playground.js")
    for symbol in ("cli_parse", "cli_spec", "cli_completions", "engine/mooncli.js"):
        check(symbol in pjs, f"playground.js: must call engine symbol {symbol}")
    check("import(" in pjs, "playground.js: engine must be loaded as a compiled module")

    # 9. Logo + README.
    logo = read("docs/assets/logo.svg")
    check('xmlns="http://www.w3.org/2000/svg"' in logo, "logo.svg: missing xmlns")
    check('viewBox="0 0 128 128"' in logo, "logo.svg: unexpected viewBox")
    check(logo.count("<path") >= 1 and logo.count("<rect") == 1, "logo.svg: expected one crescent path and one cursor bar")
    check('width="100%"' not in logo and 'height="100%"' not in logo, "logo.svg: must not use a boxed container")
    readme = read("README.md")
    for url in (
        "https://moonbitstack.github.io/mooncli/",
        "https://moonbitstack.github.io/mooncli/guide.html",
        "https://moonbitstack.github.io/mooncli/api.html",
        "https://moonbitstack.github.io/mooncli/playground.html",
        "https://mooncakes.io/docs/moonbitstack/mooncli",
        "docs/assets/logo.svg",
    ):
        check(url in readme, f"README.md: missing top entry {url}")
    check(not CJK.search(readme), "README.md: contains non-English CJK characters")

    # 10. Browser engine artifact.
    engine = DOCS / "engine" / "mooncli.js"
    check(engine.is_file(), "docs/engine/mooncli.js is missing: run the docs workflow build step")
    if engine.is_file():
        bundle = engine.read_text(encoding="utf-8", errors="replace")
        for symbol in ("cli_spec", "cli_parse", "cli_completions"):
            check(re.search(rf"export\s*\{{[^}}]*\b{symbol}\b", bundle) is not None, f"mooncli.js: missing export {symbol}")
        check(len(bundle) > 10_000, "mooncli.js: unexpectedly small build output")
    gitignore = read(".gitignore")
    check("docs/engine/" in gitignore, ".gitignore: docs/engine/ must be ignored")
    moonignore = read(".moonignore")
    check("src/examples/" in moonignore, ".moonignore: examples must be excluded from the package")

    # 11. Docs workflow properties.
    workflow = read(".github/workflows/docs.yml")
    for needle in ("name: Docs", "ubuntu-26.04", "actions/configure-pages@v6", "actions/upload-pages-artifact@v5", "actions/deploy-pages@v5", "src/examples/browser", "docs/engine", "scripts/gen_api.py", "scripts/check_snippets.py", "scripts/check_site.py"):
        check(needle in workflow, f"docs.yml: missing {needle}")

    if failures:
        print(f"check_site: {len(failures)} failure(s) out of {checks} checks", file=sys.stderr)
        for item in failures:
            print("  - " + item, file=sys.stderr)
        return 1
    print(f"check_site: {checks} checks passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
