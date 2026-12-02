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
PAGES = {
    "": ("Home", "A terminal UI toolkit for Goose"),
    "start": ("Quickstart", "Install Goose and draw your first Loon frame"),
    "docs": ("Docs", "Build, test, and understand Loon terminal apps"),
}
DOCS_REDIRECTS = {"guides": "", "architecture": "#architecture"}
ASSETS = (
    "site.css", "site.js", "favicon.png", "dashboard.webp", "search.webp", "map.webp",
    "layout-preview.webp", "counter-preview.webp", "headless-preview.webp",
    "copy-16.svg", "check-16.svg", "x-16.svg", "file-16.svg", "octicons-LICENSE.txt",
)
SNIPPETS = ("hello.goose", "layout.goose", "counter-posix.goose", "headless.goose")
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
  <script defer src="@ROOT@assets/site.js"></script>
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


def build(source, output):
    source = source.resolve(strict=True)
    output = output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    (output / ".nojekyll").touch()
    (output / "assets").mkdir(exist_ok=True)
    for asset in ASSETS:
        copyfile(source / "assets" / asset, output / "assets" / asset)

    snippets = {name: (source / "snippets" / name).read_text(encoding="utf-8") for name in SNIPPETS}
    fragments = {
        name: (source / "fragments" / f"{name}.html").read_text(encoding="utf-8").strip()
        for name in FRAGMENTS
    }
    snippets["counter-windows.goose"] = snippets["counter-posix.goose"].replace(
        "loon.terminal.posix", "loon.terminal.windows"
    ).replace("loon_posix::Session", "loon_windows::Session")
    (output / "code").mkdir(exist_ok=True)
    for name, snippet in snippets.items():
        (output / "code" / name).write_text(snippet, encoding="utf-8")

    html_pages = {}
    for slug, (label, description) in PAGES.items():
        root = "../" if slug else "./"
        navigation = []
        for page, (page_label, _) in PAGES.items():
            if not page:
                continue
            current = ' aria-current="page"' if slug == page else ""
            navigation.append(f'<a href="{root}{page}/"{current}>{page_label}</a>')
        content = (source / "pages" / f"{slug or 'home'}.html").read_text(encoding="utf-8")
        content = re.sub(r"\[\[include:([a-z-]+)\]\]", lambda match: fragments[match[1]], content)
        content = re.sub(
            r"\[\[code:([a-z-]+\.goose)\]\]",
            lambda match: listing(snippets[match[1]], match[1]),
            content,
        )
        page = SHELL.substitute(
            title=f"{label} · Loon" if slug else "Loon · Terminal UI for Goose",
            description=description,
            canonical=SITE_URL + (slug + "/" if slug else ""),
            root=root,
            navigation="".join(navigation),
            content=content,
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
    print(f"Built {len(PAGES)} pages, {len(DOCS_REDIRECTS)} redirects, and {len(snippets)} source downloads in {output}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="directory containing the reviewed Pages sources")
    parser.add_argument("output", type=Path, help="directory for the rendered site")
    args = parser.parse_args()
    build(args.source, args.output)
