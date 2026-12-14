"""Build the public Loon GitHub Pages site using Python's standard library."""

import argparse
from html import escape
from html.parser import HTMLParser
from pathlib import Path
import re
from shutil import copyfile
from string import Template
from urllib.parse import unquote, urlsplit

SITE_URL = "https://nicodes.github.io/loon/"
# slug: (navigation group, label, description). Groups appear in the main navigation in this order.
PAGES = {
    "": ("", "Home", "A terminal UI library for Goose: layout, widgets, pixels, input, sessions and headless tests"),
    "start": ("Quickstart", "Quickstart", "Install Goose, import Loon and draw your first frame"),
    "guides": ("Guides", "Guides", "Task-oriented guides to every area of Loon"),
    "guides/layout": ("Guides", "Layout and widgets", "Arrange regions and draw panels, tables, lists, charts and editors"),
    "guides/editor": ("Guides", "Code editor", "Edit source files of any size: selection, undo, clipboard, find, highlighting hooks and gutter marks"),
    "guides/styling": ("Guides", "Styling and color profiles", "Styles, patches, palettes and how colors degrade on limited terminals"),
    "guides/pixels": ("Guides", "Pixels and images", "Draw RGBA pixels and images with block, sextant, octant and braille cells"),
    "guides/input": ("Guides", "Input, keys and mouse", "Decode events, track held keys and enable mouse, paste and kitty keyboard modes"),
    "guides/sessions": ("Guides", "Sessions and viewports", "Run terminal sessions, event loops, timers, effects and inline viewports"),
    "guides/interrupts": ("Guides", "Interrupts", "Handle Ctrl+C, SIGTERM and SIGHUP the same way on every system"),
    "guides/processes": ("Guides", "Child processes", "Run an editor or shell from inside a session and come back cleanly"),
    "guides/capabilities": ("Guides", "Capabilities", "Probe what the terminal supports and detect it from the environment"),
    "guides/testing": ("Guides", "Headless testing", "Test applications with an in-memory session, frame assertions and scrollback"),
    "api": ("API", "API reference", "Every public function, type and constant in Loon, generated from source"),
    "docs": ("Docs", "Docs", "How Loon renders, reads events and selects a terminal backend, and how to run its examples"),
    "benchmarks": ("Benchmarks", "Benchmarks", "Loon against Ratatui 0.30: method, results with a verdict per scenario and how to rerun them"),
    "contribute": ("Contribute", "Contributing", "Commands for building, testing and publishing Loon"),
}
DOCS_REDIRECTS = {"architecture": "#architecture"}
PAGE_SCRIPTS = {"api": ("api.js",)}
ASSETS = (
    "site.css", "site.js", "api.js", "favicon.png", "dashboard.webp", "search.webp", "map.webp",
    "headless-preview.webp",
    "copy-16.svg", "check-16.svg", "x-16.svg", "file-16.svg", "terminal-16.svg",
    "octicons-LICENSE.txt",
)
SNIPPETS = (
    "hello.goose", "layout.goose", "arrange.goose", "widgets.goose", "charts.goose", "plots.goose", "styling.goose", "pixels.goose", "editor.goose", "code-editor.goose",
    "events.goose", "keys.goose", "held.goose", "counter.goose", "viewports.goose", "interrupts.goose",
    "process.goose", "shellout.goose", "trap.goose", "capabilities.goose", "headless.goose", "compare.goose",
)
FRAGMENTS = ("install-goose", "import-loon")
GOOSE_TOKEN = re.compile(
    r'(?P<string>"(?:[^"\\]|\\.)*")|(?P<keyword>\b(?:assert|const|else|fn|from|if|import|let|match|return|var)\b)'
    r"|(?P<number>\b(?:0x[0-9a-f]+|\d+(?:\.\d+)?)\b)"
)

SHELL = Template("""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="description" content="$description">
  <meta name="theme-color" content="#101419">
  <meta property="og:title" content="$title">
  <meta property="og:description" content="$description">
  <meta property="og:image" content="https://nicodes.github.io/loon/assets/dashboard.webp">
  <title>$title</title>
  <link rel="canonical" href="$canonical">
  <link rel="icon" type="image/png" href="@ROOT@assets/favicon.png">
  <link rel="stylesheet" href="@ROOT@assets/site.css">
  <script defer src="@ROOT@assets/site.js"></script>$scripts
</head>
<body>
  <a class="skip" href="#main">Skip to content</a>
  <header class="masthead">
    <div class="wrap masthead-inner">
      <a class="brand" href="$root" aria-label="Loon home"><span class="brand-icon" aria-hidden="true">›_</span>Loon</a>
      <nav class="navigation" aria-label="Main navigation">$navigation<a href="https://github.com/nicodes/loon">GitHub</a></nav>
    </div>
  </header>
  <main id="main">
$content
  </main>
</body>
</html>
""")

REDIRECT = Template("""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Docs · Loon</title>
  <link rel="canonical" href="$canonical">
  <script>location.replace("../docs/" + location.search + (location.hash || "$fragment"));</script>
</head>
<body>
  <p>Continue to the <a href="../docs/$fragment">Loon docs</a>.</p>
</body>
</html>
""")


def highlight_goose(source):
    parts = []
    end = 0
    for match in GOOSE_TOKEN.finditer(source):
        parts.append(escape(source[end:match.start()]))
        parts.append(f'<span class="syntax-{match.lastgroup}">{escape(match[0])}</span>')
        end = match.end()
    parts.append(escape(source[end:]))
    return "".join(parts)


def listing(source, filename):
    return (
        '<div class="listing"><div class="listing-bar">'
        f'<strong><span class="file-icon" aria-hidden="true"></span>{filename}</strong>'
        f'<button type="button" class="copy" data-copy aria-label="Copy {filename}" title="Copy code" hidden></button></div>'
        f'<pre tabindex="0"><code>{highlight_goose(source.rstrip())}</code></pre></div>'
    )


def shell_listing(source):
    return (
        '<div class="listing"><div class="listing-bar">'
        '<strong><span class="terminal-icon" aria-hidden="true"></span>Terminal</strong>'
        '<button type="button" class="copy" data-copy aria-label="Copy commands" title="Copy commands" hidden></button></div>'
        f'<pre tabindex="0"><code>{escape(source.strip())}</code></pre></div>'
    )


def output_figure(command, text):
    return (
        '<figure class="output"><figcaption class="command-bar">'
        f'<span class="terminal-prompt" aria-hidden="true">$</span><code>{escape(command)}</code>'
        '<button type="button" class="copy" data-copy aria-label="Copy command" title="Copy command" hidden></button>'
        f'</figcaption><pre>{escape(text.rstrip())}</pre></figure>'
    )


def guide_navigation(current):
    links = []
    for slug, (group, label, _) in PAGES.items():
        if group != "Guides" or slug == "guides":
            continue
        marker = ' aria-current="page"' if slug == current else ""
        links.append(f'<a href="@ROOT@{slug}/"{marker}>{escape(label)}</a>')
    overview = ' aria-current="page"' if current == "guides" else ""
    return (
        '<details open><summary>Guides</summary><div class="on-page-subsections" role="group" aria-label="Guides">'
        f'<a href="@ROOT@guides/"{overview}>Overview</a>' + "".join(links) + "</div></details>"
    )


class PageLinks(HTMLParser):
    def __init__(self):
        super().__init__()
        self.ids = set()
        self.references = []

    def handle_starttag(self, tag, attributes):
        for name, value in attributes:
            if name == "id":
                if value in self.ids:
                    raise ValueError(f"Duplicate ID {value!r}")
                self.ids.add(value)
            elif name in {"href", "src"} and value:
                self.references.append(value)


def check_links(output, pages):
    for source, page in pages.items():
        for reference in page.references:
            address = urlsplit(reference)
            if address.scheme or address.netloc:
                continue
            if address.path.startswith("/"):
                raise ValueError(f"{source.name} uses a root-relative link {reference!r}")
            target = (source.parent / unquote(address.path)).resolve() if address.path else source
            if target.is_dir():
                target /= "index.html"
            if not target.is_relative_to(output) or not target.is_file():
                raise ValueError(f"{source.name} links to missing output {reference!r}")
            if address.fragment and target in pages and unquote(address.fragment) not in pages[target].ids:
                raise ValueError(f"{source.name} links to missing anchor {reference!r}")


def render(content, slug, source, snippets, fragments, outputs):
    content = re.sub(r"\[\[include:([a-z-]+)\]\]", lambda match: fragments[match[1]], content)
    content = re.sub(
        r"\[\[code:([a-z-]+\.goose)\]\]",
        lambda match: listing(snippets[match[1]], match[1]),
        content,
    )
    content = re.sub(
        r"\[\[output:([a-z-]+\.goose)\]\]",
        lambda match: output_figure(f"goose run {match[1]}", outputs[match[1]]),
        content,
    )
    content = re.sub(r"\[\[shell\]\]\n?(.*?)\[\[/shell\]\]", lambda match: shell_listing(match[1]), content, flags=re.S)
    content = re.sub(
        r"\[\[goose\]\]\n?(.*?)\[\[/goose\]\]",
        lambda match: listing(match[1].replace("&#91;", "["), "Goose"),
        content,
        flags=re.S,
    )
    content = content.replace("[[guide-nav]]", guide_navigation(slug))
    unresolved = re.search(r"\[\[[a-z-]+[:\]]", content)
    if unresolved:
        raise ValueError(f"{slug or 'home'}: unresolved macro near {content[unresolved.start():unresolved.start() + 40]!r}")
    return content


def build(source, output):
    source = source.resolve(strict=True)
    output = output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    (output / ".nojekyll").touch()
    (output / "assets").mkdir(exist_ok=True)
    for asset in ASSETS:
        copyfile(source / "assets" / asset, output / "assets" / asset)

    snippets = {name: (source / "snippets" / name).read_text(encoding="utf-8") for name in SNIPPETS}
    outputs = {}
    for name in SNIPPETS:
        captured = source / "snippets" / (name[: -len(".goose")] + ".out")
        if captured.exists():
            outputs[name] = captured.read_text(encoding="utf-8")
    fragments = {
        name: (source / "fragments" / f"{name}.html").read_text(encoding="utf-8").strip()
        for name in FRAGMENTS
    }
    (output / "code").mkdir(exist_ok=True)
    for name, snippet in snippets.items():
        (output / "code" / name).write_text(snippet, encoding="utf-8")
    # The downloadable platform generator is the repository's own tool, never a copy kept in the sources.
    copyfile(Path(__file__).resolve().parent / "gen_platform.goose", output / "code" / "gen_platform.goose")

    html_pages = {}
    navigation_groups = {}
    for slug, (group, label, _) in PAGES.items():
        if group and group not in navigation_groups:
            navigation_groups[group] = slug if "/" not in slug else slug.split("/")[0]
    for slug, (group, label, description) in PAGES.items():
        root = "../" * (slug.count("/") + 1) if slug else "./"
        navigation = []
        for name, target in navigation_groups.items():
            current = ' aria-current="page"' if group == name else ""
            navigation.append(f'<a href="{root}{target}/"{current}>{escape(name)}</a>')
        content = (source / "pages" / f"{slug.replace('/', '-') or 'home'}.html").read_text(encoding="utf-8")
        content = render(content, slug, source, snippets, fragments, outputs)
        scripts = "".join(f'\n  <script defer src="@ROOT@assets/{name}"></script>' for name in PAGE_SCRIPTS.get(slug, ()))
        page = SHELL.substitute(
            title=f"{label} · Loon" if slug else "Loon · Terminal UI for Goose",
            description=escape(description),
            canonical=SITE_URL + (slug + "/" if slug else ""),
            root=root,
            navigation="".join(navigation),
            content=content,
            scripts=scripts,
        ).replace("@ROOT@", root)
        path = output / slug / "index.html"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(page, encoding="utf-8")
        links = PageLinks()
        links.feed(page)
        html_pages[path] = links

    for slug, fragment in DOCS_REDIRECTS.items():
        page = REDIRECT.substitute(canonical=SITE_URL + "docs/", fragment=fragment)
        path = output / slug / "index.html"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(page, encoding="utf-8")
        links = PageLinks()
        links.feed(page)
        html_pages[path] = links

    check_links(output, html_pages)
    print(f"Built {len(PAGES)} pages, {len(DOCS_REDIRECTS)} redirects, and {len(snippets) + 1} source downloads in {output}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="directory containing the reviewed Pages sources")
    parser.add_argument("output", type=Path, help="directory for the rendered site")
    args = parser.parse_args()
    build(args.source, args.output)
