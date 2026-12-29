#!/usr/bin/env python3
"""Audit French resources on macOS. Use --since REF to fail only on new gaps."""
import argparse
from collections import Counter
import io
import json
from pathlib import Path
import re
import subprocess
import tarfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
KEY = r'"((?:[^"\\\n]|\\.)*)"'
ENTRY = re.compile(r"^\s*" + KEY + r"\s*=", re.MULTILINE)
LOOKUP = re.compile(
    r"\b(?:NSLocalizedString\(|String\(\s*localized:|\bL\(|"
    r"Text\(|Button\(|TextField\(|Toggle\(|Label\(|"
    r"accessibility(?:Label|Hint)\(|section\()\s*" + KEY
)
FORMAT = re.compile(r"%%|%(?:(\d+)\$)?[-+#0]*\d*(?:\.\d+)?((?:hh|ll|[hlLzjt])?[diouxXfFeEgGaAcsp@])")
LOCALIZABLE = "Localizable.strings"
LOCALES = ("en", "fr")
RESOURCE_FILES = tuple(
    f"md-preview/{lang}.lproj/{file}"
    for lang in LOCALES
    for file in (LOCALIZABLE, "Localizable.stringsdict", "MainMenu.strings")
)
MENU = "md-preview/Base.lproj/MainMenu.xib"


def source_path(path):
    return path.endswith(".swift") and path.startswith(("md-preview/", "quick-look/"))


def read_tree(root, revision=None):
    if revision:
        moved = subprocess.run(["git", "cat-file", "-e", f"{revision}:macos/md-preview"], cwd=root, capture_output=True)
        tree_of_app = f"{revision}:macos" if moved.returncode == 0 else revision
        archive = subprocess.check_output(
            ["git", "archive", tree_of_app, "md-preview", "quick-look"], cwd=root.parent
        )
        with tarfile.open(fileobj=io.BytesIO(archive)) as tree:
            return {
                item.name: tree.extractfile(item).read()
                for item in tree
                if item.isfile() and (source_path(item.name) or item.name in (*RESOURCE_FILES, MENU))
            }
    paths = [*RESOURCE_FILES, MENU]
    paths.extend(
        item.relative_to(root).as_posix()
        for folder in ("md-preview", "quick-look")
        for item in (root / folder).rglob("*.swift")
        if source_path(item.relative_to(root).as_posix())
    )
    return {path: (root / path).read_bytes() for path in paths}


def plist(data):
    return json.loads(subprocess.check_output(
        ["plutil", "-convert", "json", "-o", "-", "--", "-"], input=data
    ))


def format_signature(value):
    arguments = {}
    next_index = 1
    for match in FORMAT.finditer(value):
        index, kind = match.groups()
        if kind:
            arguments.setdefault(int(index) if index else next_index, set()).add(kind)
            if not index:
                next_index += 1
    return arguments


def swift_keys(path, content):
    for match in LOOKUP.finditer(content):
        key = match.group(1)
        if not key or "\\(" in key or key.startswith(("http://", "https://")):
            continue
        try:
            key = json.loads('"' + key + '"')
        except json.JSONDecodeError:
            continue
        if any(letter.isalpha() for letter in key):
            yield key, f"{path}:{content.count(chr(10), 0, match.start()) + 1}"


def audit(tree):
    issues = {}

    def issue(kind, key, where):
        issues.setdefault((kind, key), set()).add(where)

    catalogs = {
        (lang, file): plist(tree[f"md-preview/{lang}.lproj/{file}"])
        for lang in LOCALES for file in (LOCALIZABLE, "Localizable.stringsdict", "MainMenu.strings")
    }
    for file in (LOCALIZABLE, "MainMenu.strings", "Localizable.stringsdict"):
        en, fr = (catalogs[lang, file] for lang in LOCALES)
        for lang, current, other in (("fr", fr, en), ("en", en, fr)):
            path = f"md-preview/{lang}.lproj/{file}"
            for key in other.keys() - current.keys():
                issue(f"{file}: missing {lang}", key, path)
            if file == LOCALIZABLE:
                for key, total in Counter(ENTRY.findall(tree[path].decode("utf-8-sig"))).items():
                    if total > 1:
                        issue(f"{file}: duplicate {lang}", key, path)
        for key in en.keys() & fr.keys():
            if file != "Localizable.stringsdict":
                if not fr[key].strip():
                    issue(f"{file}: empty fr", key, file)
                if format_signature(en[key]) != format_signature(fr[key]):
                    issue(f"{file}: placeholder mismatch", key, file)
                continue
            rule_key = "NSStringLocalizedFormatKey"
            en_names = set(re.findall(r"%#@([^@]+)@", en[key][rule_key]))
            fr_names = set(re.findall(r"%#@([^@]+)@", fr[key][rule_key]))
            if en_names != fr_names:
                issue("plural: mismatched variables", key, file)
            for name in en_names | fr_names:
                for lang, catalog in (("en", en), ("fr", fr)):
                    rule = catalog[key].get(name, {})
                    rule_type = rule.get("NSStringFormatSpecTypeKey")
                    value_type = rule.get("NSStringFormatValueTypeKey")
                    forms = [value for form, value in rule.items() if not form.startswith("NS")]
                    if (rule_type != "NSStringPluralRuleType" or not rule.get("other")
                        or any(format_signature(value) not in ({}, {1: {value_type}}) for value in forms)):
                        issue(f"plural: invalid format ({lang})", key, file)
                if en[key].get(name, {}).get("NSStringFormatValueTypeKey") != fr[key].get(name, {}).get("NSStringFormatValueTypeKey"):
                    issue("plural: mismatched types", key, file)

    for item in ET.fromstring(tree[MENU]).iter("menuItem"):
        if item.get("title") and item.get("id"):
            key = item.get("id") + ".title"
            for lang in LOCALES:
                if key not in catalogs[lang, "MainMenu.strings"]:
                    issue(f"XIB menu: missing {lang}", key + " " + item.get("title"), MENU)

    for path, raw in tree.items():
        if not source_path(path):
            continue
        for key, where in swift_keys(path, raw.decode("utf-8-sig")):
            for lang in LOCALES:
                if all(key not in catalogs[lang, file] for file in (LOCALIZABLE, "Localizable.stringsdict")):
                    issue(f"Swift candidate: missing {lang}", key, where)
    return issues


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--since", help="Git revision whose known findings are reported as existing.")
    parser.add_argument("--root", type=Path, default=ROOT, help="Checkout to scan.")
    args = parser.parse_args()
    baseline = audit(read_tree(args.root, args.since)) if args.since else {}
    current = audit(read_tree(args.root))
    for (kind, key), where in sorted(current.items()):
        label = "existing" if (kind, key) in baseline else "new"
        print(f"{label}\t{kind}\t{key}\t{', '.join(sorted(where))}")
    new = current.keys() - baseline.keys()
    resolved = baseline.keys() - current.keys()
    print(f"{len(current)} findings; {len(new)} new; {len(resolved)} resolved.")
    return bool(new)


if __name__ == "__main__":
    raise SystemExit(main())
