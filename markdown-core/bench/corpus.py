#!/usr/bin/env python3
"""The documents that the benchmarks measure.

Each one but the short one (a file of the repository) is made one time, with a fixed seed, and kept in
`markdown-core/build/bench/corpus`. So each run and each build reads the
same bytes, and the time to make a document is never in a measurement.
Change VERSION when a document changes: the old numbers are then of
another text.

    markdown-core/bench/corpus.py        # makes them all and lists them
"""
from __future__ import annotations

import random
import re
import struct
import subprocess
import zlib
from pathlib import Path

CORE = Path(__file__).resolve().parents[1]
SHORT = CORE / "bench" / "short.md"
FOLDER = CORE / "build" / "bench" / "corpus"
VERSION = 3
# The long document: the short one this many times, about 1 MB.
LONG_COPIES = 128
# The commit that the real documents are read from, so they never change.
REAL_COMMIT = "e5b33f1e"
REAL_FILES = ("markdown-core/AGENTS.md", "CHANGELOG.md", "README.md")

CONSONANTS = "b c d f g h j k l m n p r s t v w z ch sh th st tr pl".split()
VOWELS = "a e i o u ai ea ou".split()
# Words of other alphabets, so that a text has more than one font.
OTHER_WORDS = "αλφα βήτα γάμμα δέλτα слово текст книга страница naïve café über señor 🙂 ✅".split()


class Text:
    """Words and sentences from one seed."""

    def __init__(self, seed: int) -> None:
        self.random = random.Random(seed)

    def word(self) -> str:
        if self.random.random() < 0.02:
            return self.random.choice(OTHER_WORDS)
        syllables = self.random.choice((1, 1, 2, 2, 2, 3, 3, 4))
        return "".join(self.random.choice(CONSONANTS) + self.random.choice(VOWELS) for _ in range(syllables))

    def words(self, low: int, high: int) -> str:
        return " ".join(self.word() for _ in range(self.random.randint(low, high)))

    def inline(self) -> str:
        """Some words, sometimes with a style."""
        words = self.words(1, 4)
        kind = self.random.random()
        if kind < 0.05:
            return f"**{words}**"
        if kind < 0.10:
            return f"*{words}*"
        if kind < 0.14:
            return f"`{words}`"
        if kind < 0.17:
            return f"[{words}](https://example.com/{self.word()})"
        if kind < 0.18:
            return f"~~{words}~~"
        return words

    def sentence(self) -> str:
        text = " ".join(self.inline() for _ in range(self.random.randint(2, 7)))
        return text[0].upper() + text[1:] + self.random.choice(". . . ? !".split())

    def paragraph(self) -> str:
        return " ".join(self.sentence() for _ in range(self.random.randint(1, 6)))


def until(target_bytes: int, part, between: str) -> str:
    """Parts from `part()` with `between` between them, up to a size."""
    parts: list[str] = []
    size = 0
    while size < target_bytes:
        parts.append(part())
        size += len(parts[-1].encode()) + len(between)
    return between.join(parts) + "\n"


def table_lines(text: Text, rows: int, columns: int) -> str:
    """A table with a header row and `rows` more."""
    lines = ["| " + " | ".join(text.words(1, 3) for _ in range(columns)) + " |" for _ in range(rows + 1)]
    lines.insert(1, "|" + " --- |" * columns)
    return "\n".join(lines)


def prose(target_bytes: int) -> str:
    """Text of each block kind in an order that does not repeat: no word,
    line, or block is the same as one before it by design, so the caches of
    the text system and of the glyphs do not have all of it after the first
    screen."""
    text = Text(1)
    pick = text.random

    def block() -> str:
        kind = pick.random()
        if kind < 0.10:
            return "#" * pick.randint(1, 4) + " " + text.words(2, 6)
        if kind < 0.55:
            return text.paragraph()
        if kind < 0.65:
            return "\n".join(
                "  " * pick.randint(0, 2) + pick.choice(("- ", "- ", "1. ", "- [ ] ", "- [x] ")) + text.sentence()
                for _ in range(pick.randint(2, 9))
            )
        if kind < 0.72:
            return "\n".join("> " + text.sentence() for _ in range(pick.randint(1, 4)))
        if kind < 0.82:
            lines = ("    " * pick.randint(0, 3) + text.words(1, 8) for _ in range(pick.randint(3, 30)))
            return "```" + pick.choice(("", "swift", "python", "sh")) + "\n" + "\n".join(lines) + "\n```"
        if kind < 0.90:
            columns = pick.randint(2, 6)
            return table_lines(text, pick.randint(2, 12) - 1, columns)
        if kind < 0.93:
            return "---"
        return text.paragraph() + "  \n" + text.sentence()

    return until(target_bytes, block, "\n\n")


def cjk(target_bytes: int) -> str:
    """Chinese and Japanese text from 3,000 characters, the number that a
    real text of this kind uses: many glyphs that are new on each screen."""
    pick = random.Random(2)
    han = [chr(code) for code in pick.sample(range(0x4E00, 0x9FA6), 3000)]
    kana = [chr(code) for code in range(0x3041, 0x3094)] + [chr(code) for code in range(0x30A1, 0x30F7)]

    def block() -> str:
        if pick.random() < 0.08:
            return "## " + "".join(pick.choices(han, k=pick.randint(3, 10)))
        sentences = []
        for _ in range(pick.randint(1, 6)):
            letters = pick.choices(han, k=pick.randint(8, 40)) + pick.choices(kana, k=pick.randint(0, 12))
            pick.shuffle(letters)
            sentences.append("".join(letters) + pick.choice("。。、！？"))
        return "".join(sentences)

    return until(target_bytes, block, "\n\n")


def cjk_bold(target_bytes: int) -> str:
    """The text of `cjk` with bold text in each sentence that has
    punctuation at its end or on its two sides, and no blank after it."""
    pick = random.Random(6)
    words = [part for part in re.split(r"[^\u3041-\u9fa5]+", cjk(target_bytes)) if len(part) > 8]

    def block() -> str:
        return "".join(
            word[:4] + pick.choice(("**{}：**", "**{}（{}）**", "**“{}”**", "**（{}）**")).format(word[4:7], word[:2])
            + word[7:] + "。"
            for word in pick.choices(words, k=pick.randint(1, 6))
        )

    return until(target_bytes, block, "\n\n")


def table(rows: int) -> str:
    """One table: the core lays a table out in one step."""
    text = Text(3)
    lines = table_lines(text, rows, 6)
    return "# " + text.words(2, 4) + "\n\n" + lines + "\n"


MIXED_WORDS = ("alpha beta gamma delta value total Query Wide AVA WAVE office fi "
               "12:30 To: (note) file-name.md cost, done.").split()


def table_mixed(rows: int) -> str:
    """One table with the cells of a real document: words with a ":" (a
    time, "To:"), which a font can give another glyph beside digits and
    capital letters, marks, a "-" in a word, bold rows, rows with code,
    rows that start with Cyrillic words, empty cells, a column with
    another time in each row (a table of a log has one), and a last
    column of many words. The table of `table` has only words of small
    letters. The tests of the layout have such a table of their own
    (`mixed_source` in `tables_test.odin`)."""
    pick = random.Random(5)

    def words(low: int, high: int) -> str:
        return " ".join(pick.choice(MIXED_WORDS) for _ in range(pick.randint(low, high)))

    lines = ["| Id | Time | Name | Left | Center | Right | Notes |", "| --- | --- | --- | :--- | :---: | ---: | --- |"]
    for row in range(rows):
        if row % 17 == 0:
            notes = ""
        elif row % 7 == 0:
            notes = f"**{words(2, 3)}**"
        elif row % 11 == 0:
            notes = f"`{words(3, 9)}`"
        elif row % 13 == 0:
            notes = "Привет мир " + words(2, 6)
        else:
            notes = words(2, 15)
        time = f"2026-12-{row // 86400 % 28 + 1:02} {row // 3600 % 24:02}:{row // 60 % 60:02}:{row % 60:02}"
        lines.append(f"| {row} | {time} | {words(1, 3)} | {words(1, 3)} | {words(1, 3)} | {words(1, 3)} | {notes} |")
    return "# Tables\n\n" + "\n".join(lines) + "\n\nThe end of the document.\n"


def paragraph(target_bytes: int) -> str:
    """One paragraph with no empty line: the core lays a paragraph out in
    one step."""
    return until(target_bytes, Text(4).sentence, "\n")


def front() -> str:
    """The short document below front matter: the panel of keys and values
    is above the first block, with plain values, a value of two lines, a
    value that is empty, and two sequences."""
    text = Text(5)
    rows = [f"title: {text.words(3, 6)}", f"author: {text.words(2, 2)}", "date: 2026-11-27", "draft: false",
            f"tags: [{', '.join(text.word() for _ in range(6))}]", f"summary: {text.words(8, 12)}", f"  {text.words(8, 12)}",
            "license:", "aliases:"] + [f"  - {text.words(1, 3)}" for _ in range(4)]
    rows += [f"{text.word()}: {text.words(1, 5)}" for _ in range(8)]
    return "---\n" + "\n".join(rows) + "\n---\n\n" + SHORT.read_text()


def notes(target_bytes: int) -> str:
    """Text with a footnote in most paragraphs: references with a number
    or a name, inline footnotes, and the definitions at the end, some of
    more than one paragraph."""
    text = Text(6)
    definitions = []

    def block() -> str:
        paragraph = text.paragraph()
        kind = text.random.random()
        if kind < 0.6:
            number = len(definitions) + 1
            label = str(number) if text.random.random() < 0.5 else f"note-{number}"
            body = text.paragraph()
            if text.random.random() < 0.15:
                body += "\n\n    " + text.paragraph()
            definitions.append(f"[^{label}]: {body}")
            return f"{paragraph}[^{label}]"
        if kind < 0.7:
            return f"{paragraph} ^[{text.words(3, 9)}]"
        return paragraph

    body = until(target_bytes, block, "\n\n")
    return body + "\n\n" + "\n".join(definitions) + "\n"


def html_styles(target_bytes: int) -> str:
    """Prose with the tags of a style of raw HTML in most paragraphs:
    keys, a color behind text, lines under it, text below and above the
    line, small text, and the tags of the styles that Markdown has too."""
    text = Text(7)
    tags = ("kbd", "kbd", "mark", "u", "sub", "sup", "small", "b", "em", "code")

    def block() -> str:
        words = text.paragraph().split(" ")
        for _ in range(text.random.randint(0, 5)):
            at = text.random.randrange(len(words))
            tag = text.random.choice(tags)
            words[at] = f"<{tag}>{words[at]}</{tag}>"
        return " ".join(words)

    return until(target_bytes, block, "\n\n")


# The pictures of the document with images: files beside it, each of
# another size, made with it. (Width, height, how many.)
PICTURES = ((1600, 900, 20), (800, 600, 20), (90, 20, 20))


def png(path: Path, width: int, height: int, seed: int) -> None:
    """A picture of colors that change across it, as a PNG file."""
    red, green, blue = (seed * 53) % 256, (seed * 101) % 256, (seed * 197) % 256
    row = bytearray()
    for x in range(width):
        part = x * 255 // max(width - 1, 1)
        row += bytes(((red + part) % 256, (green + part // 2) % 256, blue))
    rows = b"".join(b"\x00" + bytes((value + y // 4) % 256 for value in row) if y % 16 == 0 else b"\x00" + bytes(row)
                    for y in range(height))

    def chunk(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(rows, 6)) + chunk(b"IEND", b""))


def pictures() -> str:
    """Text with images of files beside the document: large ones alone in
    a paragraph, and small ones in a row in a line of text. Each file is
    in the text three times, which is one picture for the page."""
    text = Text(7)
    folder = FOLDER / "pictures"
    folder.mkdir(parents=True, exist_ok=True)
    names = []
    for width, height, count in PICTURES:
        for n in range(count):
            name = f"p{width}-{n}.png"
            png(folder / name, width, height, len(names))
            names.append((name, width))
    parts = ["# " + text.words(2, 4)]
    for _ in range(3):
        for name, width in names:
            if width < 200:
                parts.append(f"{text.sentence()} ![{text.words(1, 2)}](pictures/{name}) ![{text.words(1, 2)}](pictures/{name}) {text.sentence()}")
            else:
                parts.append(text.paragraph())
                parts.append(f"![{text.words(1, 3)}](pictures/{name})")
        parts.append("## " + text.words(2, 4))
    return "\n\n".join(parts) + "\n"


def diagrams() -> str:
    """Text with diagrams of the flowchart type, which the core draws as
    figures: small ones, long chains across, trees down, and ones with
    groups (subgraphs) and styles, a paragraph between each two."""
    text = Text(11)
    shapes = ("[{}]", "({})", "{{{{{}}}}}", "([{}])", "[({})]", "(({}))")
    parts = ["# " + text.words(2, 4)]
    for n in range(60):
        parts.append(text.paragraph())
        nodes = 4 + n % 13
        direction = ("LR", "TD", "TB", "RL")[n % 4]
        lines = [f"flowchart {direction}"]
        for i in range(nodes):
            label = shapes[(i + n) % len(shapes)].format(text.words(1, 3))
            lines.append(f"  n{i}{label}")
        for i in range(1, nodes):
            parent = text.random.randrange(i)
            edge = "-->" if i % 3 else f"-->|{text.words(1, 2)}|"
            lines.append(f"  n{parent} {edge} n{i}")
        if n % 5 == 0:
            lines.append(f"  subgraph g{n} [{text.words(1, 2)}]")
            lines += [f"    n{i}" for i in range(min(3, nodes))]
            lines.append("  end")
        if n % 7 == 0:
            lines.append("  style n0 fill:#fd8,stroke:#333")
        parts.append("```mermaid\n" + "\n".join(lines) + "\n```")
        if n % 10 == 9:
            parts.append("## " + text.words(2, 4))
    return "\n\n".join(parts) + "\n"


def real() -> str:
    """Documents of this repository as they were at one commit."""
    parts = []
    for name in REAL_FILES:
        shown = subprocess.run(["git", "-C", CORE, "show", f"{REAL_COMMIT}:{name}"], capture_output=True, text=True)
        if shown.returncode != 0:
            raise RuntimeError(f"cannot read {name} at {REAL_COMMIT}: the history of the repository is not here")
        parts.append(shown.stdout)
    return "\n\n".join(parts)


# In the order of a table. The first two are the ones that BENCHMARKS.md
# has recorded since the first row. The short one is a file of the
# repository, and the long one is made from it.
MAKERS = {
    "short": None,
    "long": lambda: "\n\n".join([SHORT.read_text()] * LONG_COPIES),
    "prose": lambda: prose(1_000_000),
    "cjk": lambda: cjk(300_000),
    "table": lambda: table(2000),
    "paragraph": lambda: paragraph(60_000),
    "real": real,
    "html": lambda: html_styles(300_000),
    "front": front,
    "notes": lambda: notes(300_000),
    "pictures": pictures,
    "diagrams": diagrams,
    "cjk-bold": lambda: cjk_bold(300_000),
    "table-mixed": lambda: table_mixed(2000),
    "table-mixed20": lambda: table_mixed(20000),
    "prose5": lambda: prose(5_000_000),
    "prose10": lambda: prose(10_000_000),
}
# Only by name: the two largest take minutes for a run of all cases, and
# the two tables of mixed cells are a second and a third table, and
# `cjk-bold` is `cjk` again for one rule of the parser.
LARGE = ("cjk-bold", "table-mixed", "table-mixed20", "prose5", "prose10")
NAMES = tuple(name for name in MAKERS if name not in LARGE)


def document(name: str) -> Path:
    """The file of a document, made when it is not there yet."""
    if name == "short":
        return SHORT
    path = FOLDER / f"{name}-v{VERSION}.md"
    # The long one again after a change of the short one.
    if not path.exists() or (name == "long" and path.stat().st_mtime < SHORT.stat().st_mtime):
        FOLDER.mkdir(parents=True, exist_ok=True)
        path.write_text(MAKERS[name](), encoding="utf-8")
    return path


def documents(names: str) -> list[tuple[str, Path]]:
    """The documents of a list such as "short,long", or of "all"."""
    chosen = NAMES if names == "all" else tuple(names.split(","))
    unknown = [name for name in chosen if name not in MAKERS]
    if unknown:
        raise SystemExit(f"no document {', '.join(unknown)}; the documents are: {', '.join(MAKERS)}")
    return [(name, document(name)) for name in chosen]


def add_argument(parser) -> None:
    """The --documents option of a benchmark program."""
    parser.add_argument("--documents", default="short,long",
                        help=f"a list of {', '.join(NAMES)}, or all (default short,long); "
                        f"also {', '.join(LARGE)} (Chinese and Japanese text with bold text, two tables of mixed cells, of 2,000 and 20,000 rows, "
                        "and prose of 5 and 10 MB), which all does not include")


if __name__ == "__main__":
    for name, path in documents(",".join(MAKERS)):
        print(f"{name:13} {path.stat().st_size / 1024:8.0f} KB  {path}")
