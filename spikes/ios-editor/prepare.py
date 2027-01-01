#!/usr/bin/env python3
"""Copies the MarkdownEngine sources Dosa pins into ./Engine and adapts them to UIKit.

Throwaway code for the iOS editor test. The real port lives in the engine fork;
this only answers whether its parser, styler and drawing work on a TextKit 2
UITextView before that port is started.
"""

import pathlib
import re
import shutil
import subprocess
import sys

HERE = pathlib.Path(__file__).resolve().parent
REPO = HERE.parent.parent
CHECKOUT = HERE / ".engine-checkout"
OUT = HERE / "Engine"

FILES = {
    "Parser": None,
    "Styling": None,
    "Services": None,
    "Configuration": None,
    "Renderer": [
        "MarkdownTextLayoutFragment.swift",
        "LayoutBridge.swift",
        "TaskCheckboxGeometry.swift",
        "EmbeddedImageCache.swift",
    ],
    "Input": None,
}


def pinned_engine():
    manifest = (REPO / "Package.swift").read_text()
    match = re.search(
        r'url:\s*"([^"]*swift-markdown-engine[^"]*)",\s*revision:\s*"([0-9a-f]{40})"',
        manifest,
    )
    if not match:
        sys.exit("Package.swift no longer pins swift-markdown-engine by revision")
    return match.group(1), match.group(2)


def checkout():
    url, revision = pinned_engine()
    if not CHECKOUT.exists():
        subprocess.run(["git", "clone", "--quiet", url, str(CHECKOUT)], check=True)
    subprocess.run(["git", "-C", str(CHECKOUT), "checkout", "--quiet", revision], check=True)
    print(f"engine {revision}")
    return CHECKOUT / "Sources" / "MarkdownEngine"


def replace_function(source, signature_start, new_text):
    """Swaps a whole function, found by the start of its signature, for `new_text`."""
    start = source.find(signature_start)
    if start < 0:
        sys.exit(f"function not found: {signature_start}")
    depth = 0
    index = source.index("{", start)
    while True:
        if source[index] == "{":
            depth += 1
        elif source[index] == "}":
            depth -= 1
            if depth == 0:
                break
        index += 1
    return source[:start] + new_text + source[index + 1:]


def adapt(name, source):
    source = re.sub(r"^import AppKit$", "import UIKit", source, flags=re.M)
    # AppKit methods that UIKit spells as properties, or not at all.
    source = source.replace("selectedRange()", "selectedRange")
    source = source.replace("textView.textStorage?", "textView.optionalTextStorage?")
    source = source.replace("tv.textStorage?", "tv.optionalTextStorage?")
    source = source.replace("tv.selectedRanges.map { $0.rangeValue }", "[tv.selectedRange]")

    if name == "MarkdownListHandler.swift":
        source = replace_function(
            source,
            "static func performEdit(",
            "static func performEdit(_ textView: NSTextView, replace range: NSRange, with string: String) {\n"
            "        textView.performEdit(replace: range, with: string)\n"
            "    }",
        )
    if name == "MarkdownInputHandler.swift":
        source = replace_function(
            source,
            "private static func insertTextProgrammatically(",
            "private static func insertTextProgrammatically(_ textView: NSTextView, text: String, at range: NSRange, cursorAfter: Int) {\n"
            "        textView.performEdit(replace: range, with: text)\n"
            "        textView.setSelectedRange(NSRange(location: cursorAfter, length: 0))\n"
            "    }",
        )
    return source


def main():
    engine = checkout()
    shutil.rmtree(OUT, ignore_errors=True)
    OUT.mkdir()
    for folder, names in FILES.items():
        paths = sorted((engine / folder).glob("*.swift")) if names is None else [
            engine / folder / n for n in names
        ]
        for path in paths:
            (OUT / path.name).write_text(adapt(path.name, path.read_text()))
    print(f"wrote {len(list(OUT.glob('*.swift')))} files to {OUT}")


if __name__ == "__main__":
    main()
