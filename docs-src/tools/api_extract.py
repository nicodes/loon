"""Extract the public Loon API (declarations, doc comments, line numbers) from Goose source.

Public means every top-level fn, struct, enum and selected const whose name does not start with
`detail_`. Declarations are read from the source text, never from older documentation.
"""

import re
from pathlib import Path

# (module title, slug, namespace, [source files], blurb)
MODULES = [
    ("Layout", "layout", "src/core/layout.goose"),
    ("Frames", "frame", "src/core/frame.goose"),
    ("Scrollback and frame composition", "memory", "src/core/memory.goose"),
    ("Styles and colors", "style", "src/core/style.goose"),
    ("Palettes", "palettes", "src/core/palettes.goose"),
    ("Text measurement", "text", "src/core/text.goose"),
    ("Paragraphs and spans", "paragraph", "src/core/paragraph.goose"),
    ("Borders, blocks and panels", "borders", "src/widgets/borders.goose"),
    ("Gauges, sparklines, bar charts and scrollbars", "indicators", "src/widgets/indicators.goose"),
    ("Lists", "list", "src/widgets/list.goose"),
    ("Tables and tabs", "table", "src/widgets/table.goose"),
    ("Calendar", "calendar", "src/widgets/calendar.goose"),
    ("Canvas", "canvas", "src/widgets/canvas.goose"),
    ("Charts", "chart", "src/widgets/chart.goose"),
    ("Sub-cell bars, colour scales and heat maps", "plot", "src/widgets/plot.goose"),
    ("Pixel surface", "surface", "src/widgets/surface.goose"),
    ("Images", "image", "src/widgets/image.goose"),
    ("Sprites and logos", "sprite", "src/widgets/sprite.goose"),
    ("Navigation: fuzzy filter, scroll view, tree, file picker", "navigation", "src/widgets/navigation.goose"),
    ("Controls: key help, paginator, spinner, timers", "controls", "src/widgets/controls.goose"),
    ("Text editor", "editor", "src/widgets/editor.goose"),
    ("Code editor", "code_editor", "src/widgets/code_editor.goose"),
    ("Terminal options, viewports and ANSI output", "ansi", "src/terminal/ansi.goose"),
    ("Sessions", "session", "src/terminal/session.goose"),
    ("Live terminal sessions (import loon.terminal)", "live", "src/terminal/live.goose"),
    ("Platform backend session", "backend", "src/terminal/posix.goose"),
    ("Events and input decoding", "events", "src/terminal/events.goose"),
    ("Held keys", "keys", "src/terminal/keys.goose"),
    ("Event loop", "runtime", "src/terminal/runtime.goose"),
    ("Effects", "effects", "src/terminal/effects.goose"),
    ("Interruptions", "interrupt", "src/terminal/interrupt.goose"),
    ("Child processes", "process", "src/terminal/process.goose"),
    ("Capabilities", "capabilities", "src/terminal/capabilities.goose"),
    ("Headless testing", "testing", "src/terminal/testing.goose"),
]

PUBLIC_CONSTS = {
    "MAX_FRAME_CELLS", "MAX_FRAME_DIMENSION", "MAX_COORDINATE", "MAX_IMAGE_DIMENSION", "IMAGE_CLEAR",
    "MAX_SURFACE_DIMENSION", "MAX_SURFACE_PIXELS", "SPINNER_DOTS", "PASTE_BEGIN", "PASTE_END",
    "MAX_EVENT_BYTES", "MAX_SEQUENCE", "MAX_CLIPBOARD_BYTES",
}

DECL = re.compile(r"^(?:root\s+)?(fn|struct|enum|const)\s+([A-Za-z_][A-Za-z0-9_]*)")


def squash(text):
    return re.sub(r"\(\s+", "(", re.sub(r"\s+", " ", text).strip())


def signature(lines, start):
    """Join lines from `start` until the body brace at parenthesis depth zero."""
    depth = 0
    out = []
    for index in range(start, len(lines)):
        line = lines[index]
        for position, char in enumerate(line):
            if char == "(":
                depth += 1
            elif char == ")":
                depth -= 1
            elif char == "{" and depth == 0:
                out.append(line[:position])
                return squash(" ".join(out)), index
            elif char == ";" and depth == 0:
                out.append(line[:position])
                return squash(" ".join(out)), index
        out.append(line)
    raise ValueError(f"unterminated signature at line {start + 1}")


def block(lines, start):
    """Return the body lines of a struct or enum starting on `start`."""
    text_lines = []
    depth = 0
    opened = False
    for index in range(start, len(lines)):
        line = lines[index]
        for char in line:
            if char == "{":
                depth += 1
                opened = True
            elif char == "}":
                depth -= 1
        text_lines.append(line)
        if opened and depth == 0:
            return text_lines, index
    raise ValueError(f"unterminated block at line {start + 1}")


def extract(root, path):
    lines = (root / path).read_text(encoding="utf-8").splitlines()
    namespace = re.match(r"namespace (\w+);", lines[0]).group(1)
    items = []
    comment = []
    index = 0
    while index < len(lines):
        line = lines[index]
        if line.startswith("//"):
            comment.append(line[2:].strip())
            index += 1
            continue
        match = DECL.match(line)
        if match and not match[2].startswith("detail_"):
            kind, name = match[1], match[2]
            item = {"kind": kind, "name": name, "line": index + 1, "doc": " ".join(comment), "file": path,
                    "namespace": namespace}
            if kind == "fn":
                item["signature"], end = signature(lines, index)
            elif kind in {"struct", "enum"}:
                body, end = block(lines, index)
                item["signature"] = squash(re.sub(r"\{.*", "", body[0])) if body[0].rstrip().endswith("{") else squash(" ".join(body))
                item["body"] = body if len(body) > 1 else None
                if len(body) == 1:
                    item["signature"] = squash(body[0])
            else:
                if kind == "const" and name not in PUBLIC_CONSTS:
                    comment = []
                    index += 1
                    continue
                item["signature"], end = signature(lines, index)
                item["signature"] = re.sub(r"\s*=\s*\[.*$", " = [...]", item["signature"]) if "=" in item["signature"] and "[" in item["signature"] else item["signature"]
            items.append(item)
            index = end + 1
            comment = []
            continue
        if line.strip() and not line.startswith(("import", "namespace")):
            comment = []
        elif not line.strip():
            comment = []
        index += 1
    return items


# posix.goose and windows.goose expose the same names in namespace loon_backend. Only the contract the
# portable layer calls is public: the rest is each system's plumbing.
BACKEND_PUBLIC = {
    "Session", "options", "open", "close", "refresh_size", "input", "set_input", "area", "show", "draw", "run",
    "process", "interrupt_trap", "interrupt_release", "interrupt_pending", "interrupt_take", "interrupt_clear",
    "interrupt_request", "interrupt_depth",
}


def extract_all(root):
    root = Path(root)
    out = []
    for title, slug, path in MODULES:
        items = extract(root, path)
        if slug == "backend":
            items = [item for item in items if item["name"] in BACKEND_PUBLIC]
        out.append((title, slug, path, items))
    return out
