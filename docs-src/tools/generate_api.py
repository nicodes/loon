#!/usr/bin/env python3
"""Generate pages/api.html, the Loon API reference, from Loon's Goose source.

    python3 -B tools/generate_api.py LOON_CHECKOUT OUTPUT.html [--ref COMMIT_OR_TAG]

Every declaration, signature, field list and source line comes from the checkout. Descriptions come from
the doc comment above a declaration, or from api-descriptions.txt where the source has none.
"""

import argparse
import re
import subprocess
from html import escape
from pathlib import Path

import api_extract

GROUPS = [
    ("Core", "core", "Frames, layout, styles and text, in namespace `loon`.", ["layout", "frame", "memory", "style", "palettes", "text", "paragraph"]),
    ("Widgets", "widgets", "Widgets and graphics drawn into frames, in namespace `loon`.",
     ["borders", "indicators", "list", "table", "calendar", "canvas", "chart", "plot", "surface", "image", "sprite", "navigation", "controls", "editor", "code_editor"]),
    ("Terminal", "terminal", "Terminal options, sessions, input, loops, interruptions, processes and capabilities, in `loon` and `loon_terminal`.",
     ["ansi", "session", "live", "backend", "events", "keys", "runtime", "effects", "interrupt", "process", "capabilities"]),
    ("Testing", "testing", "The in-memory session, in `loon_test`.", ["testing"]),
]
NAMESPACES = ("loon_terminal", "loon_backend", "loon_test", "loon")
TYPE = re.compile(r"(?<![A-Za-z0-9_.])(?:(loon_terminal|loon_backend|loon_test|loon)::)?([A-Z][A-Za-z0-9_]*)(?![A-Za-z0-9_(])")


def descriptions(path):
    table = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if line and not line.startswith("#"):
            key, text = line.split(": ", 1)
            table[key] = text
    return table


def inline(text):
    return re.sub(r"`([^`]+)`", lambda m: f"<code>{escape(m[1])}</code>", escape(text, quote=False))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("loon", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--ref", help="commit or release tag to link to (default: HEAD of the checkout)")
    args = parser.parse_args()
    here = Path(__file__).resolve().parent
    ref = args.ref or subprocess.check_output(["git", "-C", str(args.loon), "rev-parse", "HEAD"], text=True).strip()
    label = f"at commit <code>{ref[:7]}</code>" if re.fullmatch(r"[0-9a-f]{40}", ref) else f"<code>{ref}</code>"
    modules = {slug: (title, path, items) for title, slug, path, items in api_extract.extract_all(args.loon)}
    described = descriptions(here / "api-descriptions.txt")

    # Anchors, and a lookup so type names in signatures can link to their declarations.
    anchors = {}
    used = set()
    types = {}
    for title, path, items in modules.values():
        for item in items:
            base = f"{item['namespace']}-{item['name']}".lower().replace("_", "-")
            anchor, count = base, 1
            while anchor in used:
                count += 1
                anchor = f"{base}-{count}"
            used.add(anchor)
            anchors[id(item)] = anchor
            if item["kind"] in {"struct", "enum"}:
                types.setdefault((item["namespace"], item["name"]), anchor)

    def link_types(signature, item):
        def replace(match):
            namespace, name = match[1], match[2]
            if name == item["name"] and (namespace or item["namespace"]) == item["namespace"]:
                return match[0]
            candidates = [namespace] if namespace else [item["namespace"], "loon"]
            for candidate in candidates:
                if (candidate, name) in types:
                    return f'<a href="#{types[(candidate, name)]}">{match[0]}</a>'
            return match[0]
        # Escape first, then link: types never contain characters that escaping changes.
        escaped = escape(signature, quote=False)
        return TYPE.sub(replace, escaped)

    sidebar, body = [], []
    total = 0
    for group, gslug, blurb, slugs in GROUPS:
        sidebar.append(f'      <details open>\n        <summary>{group}</summary>\n        <div class="on-page-subsections" role="group" aria-label="{group} modules">')
        body.append(f'    <section id="group-{gslug}" class="api-group">\n      <h2>{group}</h2>\n      <p>{inline(blurb)}</p>\n      <div class="docs-sections">')
        for slug in slugs:
            title, path, items = modules[slug]
            sidebar.append(f'          <a href="#api-{slug}">{escape(title)}</a>')
            body.append(f'        <section id="api-{slug}" class="api-module">\n          <h3>{escape(title)}</h3>')
            body.append(f'          <p class="api-file"><a href="https://github.com/nicodes/loon/blob/{ref}/{path}">{path}</a> · {len(items)} items</p>')
            for item in items:
                total += 1
                key = f"{item['namespace']}::{item['name']}"
                text = item["doc"] or described.get(key)
                if not text:
                    raise SystemExit(f"No description for {key} ({path}:{item['line']})")
                anchor = anchors[id(item)]
                sig = item["signature"]
                if item["kind"] == "fn":
                    sig = sig.replace("fn ", "fn ", 1)
                fields = ""
                if item.get("body"):
                    inner = "\n".join(line.rstrip() for line in item["body"][1:-1])
                    inner = re.sub(r"^    ", "", inner, flags=re.M)
                    count = len([l for l in inner.splitlines() if l.strip() and not l.strip().startswith("//")])
                    label = "Fields" if item["kind"] == "struct" else "Variants"
                    fields = (f'\n            <details class="api-fields"><summary>{label} ({count})</summary>'
                              f'<pre tabindex="0"><code>{escape(inner)}</code></pre></details>')
                body.append(
                    f'          <article class="api-item" id="{anchor}" data-api="{escape(key)}">\n'
                    f'            <h4><a href="#{anchor}"><code>{escape(item["name"])}</code></a>'
                    f'<span class="api-kind">{item["kind"]}</span><span class="api-ns">{item["namespace"]}</span></h4>\n'
                    f'            <pre class="api-sig" tabindex="0"><code>{link_types(sig, item)}</code></pre>\n'
                    f'            <p>{inline(text)}</p>{fields}\n'
                    f'            <p class="api-source"><a href="https://github.com/nicodes/loon/blob/{ref}/{path}#L{item["line"]}">{path}:{item["line"]}</a></p>\n'
                    f'          </article>')
            body.append("        </section>")
        sidebar.append("        </div>\n      </details>")
        body.append("      </div>\n    </section>")

    page = f'''<div class="docs-layout wrap">
  <aside class="on-page">
    <nav aria-label="On this page">
      <a href="#conventions">Reading the signatures</a>
{chr(10).join(sidebar)}
    </nav>
  </aside>
  <article class="article">
    <h1 class="visually-hidden">API reference</h1>
    <section id="conventions">
      <h2>API reference</h2>
      <p>{total} public declarations, generated from <a href="https://github.com/nicodes/loon/tree/{ref}">Loon {label}</a>. Every function, type and constant that is not prefixed with <code>detail_</code> is public.</p>
      <div class="api-filter">
        <label for="api-filter">Filter by name</label>
        <input id="api-filter" type="search" placeholder="begin, KeyTracker, run_process" autocomplete="off" spellcheck="false">
        <span id="api-count" aria-live="polite"></span>
      </div>
      <div class="note"><strong>Reading the signatures</strong>
        <p>Functions and types live in three namespaces: <code>loon</code> for frames, widgets and options, <code>loon_terminal</code> for sessions, events and loops, and <code>loon_test</code> for the in-memory session. Call them as <code>loon::text(...)</code>. A trailing <code>&amp;</code> is a mutable reference, <code>const T[:]</code> is a read-only slice, <code>T[>..]</code> is a growable array the function appends to and <code>-&gt; A, B</code> returns two values.</p>
        <p>Type parameters that name functions (<code>Paint</code>, <code>Update</code>, <code>Poll</code>, <code>Use</code>) are supplied as the trailing function arguments or trailing block of the call, for example <code>run_loop(session, model, context, update, paint)</code> or <code>run() &#123; session =&gt; ... &#125;</code>. <code>Session</code> is any session type: <code>loon_backend::Session</code> from <code>run</code>, or <code>loon_test::Session</code>.</p>
      </div>
    </section>
{chr(10).join(body)}
  </article>
</div>
'''
    args.output.write_text(page, encoding="utf-8")
    print(f"Wrote {total} declarations to {args.output}")


if __name__ == "__main__":
    main()
