#!/usr/bin/env python3
"""Bundle highlight.js into self-contained vendor files.

Downloads highlight.min.js (the common-languages bundle from
@highlightjs/cdn-assets) and the LICENSE from jsDelivr, then adds the
official grammars that the common bundle leaves out (EXTRA_LANGUAGES) and the
third-party Terraform/HCL grammar. No theme CSS: token colours come from the
app's own stylesheet.

Run from repo root:  ./macos/scripts/bundle-highlight.py [VERSION]
"""
import subprocess
import sys
from pathlib import Path

VERSION = sys.argv[1] if len(sys.argv) > 1 else "11.12.0"
CDN = f"https://cdn.jsdelivr.net/npm/@highlightjs/cdn-assets@{VERSION}"
LICENSE_URL = f"https://raw.githubusercontent.com/highlightjs/highlight.js/{VERSION}/LICENSE"
TERRAFORM_VERSION = "1.0.7"
TERRAFORM_CDN = (
    "https://cdn.jsdelivr.net/npm/@taga3s/highlightjs-terraform@"
    f"{TERRAFORM_VERSION}"
)
DEST = Path("macos/md-preview/Vendor/Highlight")
# Official grammars of the same release that are not in the common bundle.
EXTRA_LANGUAGES = ["scala"]
# Fixes of those grammars, as (text, replacement) of the minified file, or
# (text, replacement, count) for a text that is there `count` times.
# The native renderer's port (markdown-core/extensions/syntax) has the same
# fixes, so the two renderers keep the same colors; its UPSTREAM file lists
# them. A release whose text differs stops the script.
SCALA_ONE_QUOTE = (
    "{begin:'[a-z]+\"',end:'\"',\n"
    "illegal:\"\\\\n\",contains:[e.BACKSLASH_ESCAPE,a]}"
)
SCALA_THREE_QUOTES = (
    "{className:\"string\",\n"
    "begin:'[a-z]+\"\"\"',end:'\"\"\"',contains:[a],relevance:10}"
)
SCALA_NAME = (
    "/[^0-9\\n\\t \"'(),.`{}\\[\\]:;][^\\n\\t \"'(),.`{}\\[\\]:;]+"
    "|[^0-9\\n\\t \"'(),.`{}\\[\\]:;=]/"
)
GRAMMAR_FIXES = {
    "scala": [
        # A name before an "=" with no space ("def f=1", "type T=Int") ends
        # before it, and no name starts with "=" and a letter or digit, so
        # the "=" ends the declaration. A setter ("x_=") and an operator
        # ("==") are still one name.
        (
            SCALA_NAME,
            "/(?!=[\\w$])(?:[A-Za-z$](?==)|[A-Za-z_$][\\w$]*[A-Za-z0-9$](?==)|"
            + SCALA_NAME[1:-1]
            + ")/",
        ),
        # A Scala CLI directive ("//> using scala 3") stays on its line.
        (
            'begin:["//>",/\\s+/,/using/,/\\s+/,/\\S+/]',
            'begin:["//>",/[^\\S\\n\\r\\u2028\\u2029]+/,/using/,/[^\\S\\n\\r\\u2028\\u2029]+/,/\\S+/]',
        ),
        # An interpolated string with three quotes (s"""...""") is tried
        # before one with one quote, which would end at its second quote.
        (
            SCALA_ONE_QUOTE + "," + SCALA_THREE_QUOTES,
            SCALA_THREE_QUOTES + "," + SCALA_ONE_QUOTE,
        ),
        # A string with three quotes ends at the last three of a run of
        # quotes ("a""""" is the text a and two quotes), as in Scala.
        ("end:'\"\"\"'", 'end:/"""+/', 2),
        # Block comments nest ("/* a /* b */ c */"), as in the Rust grammar.
        (
            "e.C_BLOCK_COMMENT_MODE",
            'e.COMMENT("/\\\\*","\\\\*/",{contains:["self"]})',
            4,
        ),
    ],
}


def fetch(url: str) -> bytes:
    return subprocess.run(
        ["curl", "-fsSL", url],
        check=True,
        capture_output=True,
    ).stdout


def with_instance(body: str) -> bytes:
    """Wraps a script that is added after the official bundle in an IIFE
    whose `hljs` is the bundle's instance.

    The UMD bundle sets the global `hljs` in a browser but not under
    CommonJS, so the instance comes from `module.exports` there. The IIFE
    also keeps the script's names out of the global scope.
    """
    return f"""
;(function(hljs) {{
{body}
}})((typeof globalThis !== 'undefined' ? globalThis : this).hljs ||
   (typeof module !== 'undefined' ? module.exports : null));
""".encode("utf-8")


def main() -> int:
    DEST.mkdir(parents=True, exist_ok=True)

    js = fetch(f"{CDN}/highlight.min.js")
    for language in EXTRA_LANGUAGES:
        # Each file registers itself on the global `hljs`.
        grammar = fetch(f"{CDN}/languages/{language}.min.js").decode("utf-8").strip()
        for text, replacement, *count in GRAMMAR_FIXES.get(language, []):
            if grammar.count(text) != (count[0] if count else 1):
                raise RuntimeError(f"Unexpected {language} grammar text: {text}")
            grammar = grammar.replace(text, replacement)
        js += with_instance(grammar)
    license_text = fetch(LICENSE_URL)
    terraform = fetch(f"{TERRAFORM_CDN}/dist/index.js").decode("utf-8").strip()
    terraform_license = fetch(f"{TERRAFORM_CDN}/LICENSE")

    # The maintained package publishes an ES module. Its definitions are
    # otherwise browser-ready, so remove the pinned release's export footer
    # before wrapping and registering the definer in the classic script.
    export_footer = """
export default function (hljs) {
    hljs.registerLanguage("terraform", hljsDefineTerraform);
}
export { hljsDefineTerraform as definer };
""".strip()
    if not terraform.endswith(export_footer):
        raise RuntimeError("Unexpected @taga3s/highlightjs-terraform export shape")
    terraform = terraform.removesuffix(export_footer).rstrip()

    js += with_instance(
        terraform
        + "\nif (hljs) hljs.registerLanguage('terraform', hljsDefineTerraform);"
    )

    combined_license = (
        license_text.rstrip()
        + b"\n\n---\n\n"
        + f"@taga3s/highlightjs-terraform {TERRAFORM_VERSION}\n\n".encode("utf-8")
        + terraform_license
    )

    (DEST / "highlight.min.js").write_bytes(js)
    (DEST / "Highlight-LICENSE.txt").write_bytes(combined_license)
    # File name distinct so the synced-root-group resource copy doesn't
    # collide with macos/md-preview/Vendor/KaTeX/VERSION in the bundle output.
    (DEST / "Highlight-VERSION").write_text(VERSION + "\n", encoding="utf-8")

    print(f"highlight.js {VERSION} bundled to {DEST}/")
    print(f"  highlight.min.js     {(DEST / 'highlight.min.js').stat().st_size:>9} bytes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
