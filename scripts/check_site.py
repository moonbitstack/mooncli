#!/usr/bin/env python3
"""Static checks for the mooncli documentation site.

Verifies the dual-skin structure (day model kit / night light table), page
wiring, generated API coverage, the shared CSS contract (scrollbars, selection,
ligatures, motion, rounded-corner border rules), local links, English-only
pages, logo wiring, and the built browser engine.
"""

from __future__ import annotations

import html
import re
import sys
from pathlib import Path
from typing import List

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
REPO_URL = "https://github.com/moonbitstack/mooncli"
PAGES = ["index.html", "guide.html", "api.html", "playground.html"]
CJK = re.compile(r"[\u3000-\u303f\u3400-\u4dbf\u4e00-\u9fff\uff00-\uffef]")
OLD_MARK = "M81.6 24.7"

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
        "docs/assets/theme-boot.js",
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

    # 2. Pages: language, metadata, chrome, skins, links, English-only.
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
        check('src="assets/theme-boot.js"' in text, f"{name}: missing theme boot script")
        check('content="#eaf0ef"' in text and 'content="#050d14"' in text, f"{name}: missing day/night theme-color metadata")
        icon = re.search(r'<link rel="icon" href="([^"]+)"', text)
        check(icon is not None, f"{name}: missing favicon")
        if icon:
            href = html.unescape(icon.group(1))
            check(href.startswith("data:image/svg+xml"), f"{name}: favicon must be an SVG data URI")
            check("xmlns='http://www.w3.org/2000/svg'" in href, f"{name}: favicon data URI needs single-quoted xmlns")
            check("%23ffc93c" in href and "%2317140f" in href, f"{name}: favicon does not use the Offset Prompt mark")
            check(OLD_MARK not in href, f"{name}: favicon still uses the old crescent mark")
        header = re.search(r'<header class="site-head".*?</header>', text, re.S)
        footer = re.search(r'<footer class="site-foot".*?</footer>', text, re.S)
        check(header is not None and REPO_URL in header.group(0), f"{name}: header lacks GitHub repository link")
        check(footer is not None and REPO_URL in footer.group(0), f"{name}: footer lacks GitHub repository link")
        check(text.count(REPO_URL) >= 2, f"{name}: expected repository links at top and bottom")
        for target in ("index.html", "guide.html", "api.html", "playground.html", "https://mooncakes.io/docs/moonbitstack/mooncli"):
            check(target in text, f"{name}: missing navigation target {target}")
        check("themeDrawer" in text and 'data-mode="scheduled"' in text, f"{name}: missing four-state theme panel")
        for mode in ("system", "light", "dark", "scheduled"):
            check(f'data-mode="{mode}"' in text, f"{name}: missing display mode {mode}")
        check('id="tzInput"' in text, f"{name}: missing IANA timezone field")
        check("only-day" in text and "only-night" in text, f"{name}: missing dual-skin copy hooks")
        check("brand-mark" in text and "mark-g1" in text and "mark-cursor" in text, f"{name}: missing Offset Prompt brand mark")
        check(OLD_MARK not in text and "mark-moon" not in text, f"{name}: old crescent mark residue")
        current = re.findall(r'class="nav-key is-current"', text)
        check(len(current) == 1, f"{name}: expected exactly one current nav key, found {len(current)}")
        check('aria-current="page"' in text, f"{name}: missing aria-current on current nav key")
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

    # 3. index page wiring and day/night artwork.
    index = read("docs/index.html")
    check('class="sprue-svg"' in index, "index.html: missing day sprue artwork")
    check('class="stack-svg"' in index, "index.html: missing night light-table artwork")
    check('class="hero-art only-day"' in index and 'class="hero-art only-night"' in index, "index.html: hero artwork must switch by skin")
    check('href="./playground.html"' in index, "index.html: missing patchbay link")
    check('data-src="layers"' in index and 'data-src="shells"' in index and 'data-src="packages"' in index, "index.html: missing data-src counters")
    check('data-src="version"' in index, "index.html: missing data-src version")
    for snippet_id in ("typedCode", "kitAttrCode", "homeSample"):
        check(f'id="{snippet_id}"' in index, f"index.html: missing executable snippet #{snippet_id}")
    check("decal-card" in index and "core-notes" in index, "index.html: missing home kit modules")

    # 4. guide structure: eight steps, code blocks, outputs.
    guide = read("docs/guide.html")
    steps = re.findall(r'<article class="step" id="([^"]+)"', guide)
    check(len(steps) == 8, f"guide.html: expected 8 steps, found {len(steps)}")
    mbt_blocks = re.findall(r"<pre\b[^>]*data-lang=\"mbt\"", guide)
    check(len(mbt_blocks) >= 7, f"guide.html: expected at least 7 MoonBit blocks, found {len(mbt_blocks)}")
    outputs = re.findall(r'class="output-block"', guide)
    check(len(outputs) >= 7, f"guide.html: expected real output panels, found {len(outputs)}")
    check('id="helpOutput"' in guide or "Version outcome: 0.1.0" in guide, "guide.html: missing help output")
    side_links = re.findall(r'<li><a href="#([^"]+)"><b>(\d+)</b>', guide)
    check(len(side_links) == 8 and [s[0] for s in side_links] == steps, "guide.html: sidebar links must match the eight steps in order")

    # 5. playground wiring.
    play = read("docs/playground.html")
    check('src="assets/playground.js"' in play and 'type="module"' in play, "playground.html: module glue missing")
    for elem_id in ("cliLine", "envText", "configText", "resolvedList", "diagStatus", "diagBody", "errorBody", "treeRoot", "completionCode", "completionMeta", "engineBadge", "engineBadgeText", "engineWarning"):
        check(f'id="{elem_id}"' in play, f"playground.html: missing element #{elem_id}")
    for shell in ("bash", "zsh", "fish", "pwsh"):
        check(f'data-shell="{shell}"' in play, f"playground.html: missing shell tab {shell}")
    check('data-copy="#completionCode"' in play, "playground.html: missing completion copy key")
    check(len(re.findall(r'class="layer-slot"', play)) == 4, "playground.html: expected four layer slots")
    check(play.count('class="sample-key"') >= 5, "playground.html: expected sample command keys")
    check('class="deck panel result-panel"' in play, "playground.html: missing resolved output panel")
    check(play.count('class="deck panel') >= 4, "playground.html: expected four panel decks")

    # 6. API coverage against mbti.
    api = read("docs/api.html")
    mbti_decls: List[str] = []
    for mbti in sorted((ROOT / "src").rglob("pkg.generated.mbti")):
        if "examples" in mbti.relative_to(ROOT / "src").parts:
            continue
        for line in mbti.read_text(encoding="utf-8").splitlines():
            m = re.match(r"pub(?:\([a-z]+\))?\s+(?:struct|enum|suberror|trait)\s+([A-Za-z0-9_]+)", line)
            if m:
                mbti_decls.append(m.group(1))
                continue
            m = re.match(r"pub fn(?:\[[^\]]+\])?\s+([A-Za-z0-9_]+(?:::[A-Za-z0-9_]+)?)", line)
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
    check('id="apiCount"' in api and 'data-total="' in api, "api.html: missing filter counter")
    check('class="api-kind' in api, "api.html: missing item kind chips")
    check('class="api-side panel"' in api and 'page api-layout' in api, "api.html: missing API layout")
    check("No description." not in api, "api.html: public item without documentation")
    check(api.count("<path class=\"mark-g1\"") >= 2, "api.html: must repeat the Offset Prompt mark in header and footer")
    check('data-src="version"' in api or 'version <b>' in api, "api.html: missing version readout")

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
    check(re.search(r"@media\s*\(\s*(?:max-width\s*:|width\s*<=)", css) is not None, "site.css: missing narrow-width media queries")
    check('html[data-theme="light"]' in css and 'html[data-theme="dark"]' in css, "site.css: missing day/night theme token blocks")
    check('html[data-theme="light"] .only-night' in css and 'html[data-theme="dark"] .only-day' in css, "site.css: missing skin visibility switches")
    check("--font-sans" in css and "--font-mono" in css and "--accent" in css, "site.css: missing skin typography or accent tokens")
    check("backdrop-filter" in css and "color-mix(" in css, "site.css: missing modern glass or colour mixing rules")
    check("rack-head" not in css and "rack-foot" not in css and "E4572E" not in css, "site.css: old module-panel theme residue")
    check(css.count("{") == css.count("}"), "site.css: unbalanced braces")

    # 8. JS guards and theme logic.
    js = read("docs/assets/site.js")
    check("ctrlKey" in js and "metaKey" in js and "preventDefault" in js, "site.js: missing selection interception")
    check("dragstart" in js, "site.js: missing dragstart guard")
    check("sessionStorage" in js and "localStorage" not in js, "site.js: theme/timezone must use sessionStorage only")
    check("scheduled" in js and "hourCycle" in js, "site.js: scheduled theme mode missing timezone hour logic")
    check('light: "DAY"' in js and 'dark: "NIGHT"' in js, "site.js: display mode labels must be DAY / NIGHT")
    check("at-top" in js, "site.js: missing top-of-page scrollbar state")
    boot = read("docs/assets/theme-boot.js")
    check("sessionStorage" in boot and "localStorage" not in boot, "theme-boot.js: must use sessionStorage only")
    check("hourCycle" in boot and 'dataset.theme' in boot, "theme-boot.js: must pre-apply the day/night skin")
    pjs = read("docs/assets/playground.js")
    for symbol in ("cli_parse", "cli_spec", "cli_completions", "engine/mooncli.js"):
        check(symbol in pjs, f"playground.js: must call engine symbol {symbol}")
    check("import(" in pjs, "playground.js: engine must be loaded as a compiled module")

    # 9. Logo + README.
    logo = read("docs/assets/logo.svg")
    check('xmlns="http://www.w3.org/2000/svg"' in logo, "logo.svg: missing xmlns")
    check('viewBox="0 0 128 128"' in logo, "logo.svg: unexpected viewBox")
    check(logo.count("<path") == 5, "logo.svg: expected three ghost paths, one front arc and one cursor")
    check('width="100%"' not in logo and 'height="100%"' not in logo, "logo.svg: must not use a boxed container")
    check("#ffc93c" in logo and "#ff4d5e" in logo and "#2d6bff" in logo, "logo.svg: missing overprint ghost colours")
    check("prefers-color-scheme: dark" in logo and "#f6f3ea" in logo, "logo.svg: missing dark-skin front stroke")
    check(OLD_MARK not in logo and "<rect" not in logo, "logo.svg: old crescent or boxed rect residue")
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
    check("daylight model kit" in readme and "night-mode light table" in readme, "README.md: missing the two-skin site note")
    check(not CJK.search(readme), "README.md: contains non-English CJK characters")
    check(OLD_MARK not in readme, "README.md: old crescent residue")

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
