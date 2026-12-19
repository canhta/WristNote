#!/usr/bin/env python3
"""Compares the strings the compiler found with the String Catalogs (#86).

Every Debug build with SWIFT_EMIT_LOC_STRINGS writes one .stringsdata file per Swift
file, listing each key the compiler found there and the table it reads. This script
reads them from a DerivedData folder and fails on:

  missing  a key the code asks a table for that the table does not hold
  unused   a key a catalog holds that no code in the build asks for

Usage: check-strings.py <DerivedData folder>

The iPhone app's build compiles the Watch app and the Widgets with it, so it checks
everything; a Watch-only build skips the unused check for WristKit catalogs. Local: build with `-derivedDataPath`, then run this on that folder.
"""

import collections
import glob
import json
import os
import re
import sys

ROOT = os.path.realpath(os.path.join(os.path.dirname(__file__), "..", ".."))
MODULES = "Packages/WristKit/Sources"

# The folders whose catalogs each app target reads.
TARGETS = {
    "WristNote": ["Apps/iOS", "Apps/PhoneShared"],
    "WristNote Watch App": ["Apps/Watch", "Apps/Shared"],
    "WristNote Widgets": ["Apps/Widgets", "Apps/Shared"],
    "WristNote Live Activity": ["Apps/LiveActivity", "Apps/PhoneShared"],
}

# Tables whose keys the code builds at run time (`dynamicKeysResolve` and the
# InfoPlist test cover them), so the compiler cannot see them asked for.
DYNAMIC = {"BuiltInTemplates", "Disclosure", "InfoPlist"}

DEFAULT_TABLE = "Localizable"

PLACEHOLDER = re.compile(r"%(\d+\$)?(lld|@|\.?\d*f|d)")


def normalised(key):
    return PLACEHOLDER.sub("%", key)


def rel(path):
    return os.path.relpath(path, ROOT)


def catalogs_in(folders):
    """{table: (catalog path, {normalised key: key})} for the catalogs directly in folders."""
    found = {}
    for folder in folders:
        for path in glob.glob(os.path.join(ROOT, folder, "*.xcstrings")):
            with open(path, encoding="utf-8") as file:
                keys = json.load(file)["strings"]
            table = os.path.basename(path)[: -len(".xcstrings")]
            found[table] = (path, {normalised(key): key for key in keys})
    return found


def scope_of(stringsdata, source):
    """The catalog folders the code in this stringsdata file reads, or None to skip it."""
    if not source.startswith(ROOT + os.sep) or not os.path.exists(source):
        return None
    relative = rel(source)
    if "Debug" in relative.split(os.sep):
        return None
    if relative.startswith(MODULES + os.sep):
        return [os.path.join(MODULES, relative.split(os.sep)[3])]
    for part in reversed(stringsdata.split(os.sep)):
        if part.endswith(".build") and part[: -len(".build")] in TARGETS:
            return TARGETS[part[: -len(".build")]]
    return None


def main(derived_data):
    files = glob.glob(
        os.path.join(derived_data, "Build", "Intermediates.noindex", "**", "*.stringsdata"),
        recursive=True,
    )
    # scope (tuple of folders) -> table -> key -> [(source, line)]
    asked = collections.defaultdict(lambda: collections.defaultdict(lambda: collections.defaultdict(list)))
    for path in files:
        with open(path, encoding="utf-8") as file:
            data = json.load(file)
        source = data.get("source", "")
        scope = scope_of(path, source)
        if scope is None:
            continue
        for table, items in data["tables"].items():
            for item in items:
                line = item.get("location", {}).get("startingLine", 1)
                asked[tuple(scope)][table][normalised(item["key"])].append((rel(source), line))

    if not asked:
        print(f"error: no .stringsdata files of this repository under {derived_data}", file=sys.stderr)
        return 1

    problems = []
    used = set()
    read = set()
    for scope, tables in sorted(asked.items()):
        held = catalogs_in(scope)
        read.update(path for path, _ in held.values())
        for table, keys in sorted(tables.items()):
            for key, places in sorted(keys.items()):
                # The compiler names the table only when the call does; a key it files under
                # Localizable may be read from any table of the scope (`Text(template:)`,
                # a helper that takes the table later).
                candidates = held if table == DEFAULT_TABLE else {t: c for t, c in held.items() if t == table}
                hits = [(path, key) for path, held_keys in candidates.values() if key in held_keys]
                used.update(hits)
                if not hits:
                    source, line = places[0]
                    where = "any table" if table == DEFAULT_TABLE else f"table {table}"
                    problems.append(
                        (source, line, f"missing: '{key}' is asked for but {', '.join(scope)} holds it in no catalog ({where})")
                    )

    # WristKit code behind `#if !os(watchOS)` compiles only into the iPhone app, so a build
    # without it (the Watch job) cannot tell whether a module key is unused.
    iphone_built = tuple(TARGETS["WristNote"]) in asked
    if not iphone_built:
        print("note: the iPhone app is not in this build; unused keys of WristKit catalogs are not checked")
    for path in sorted(read):
        table = os.path.basename(path)[: -len(".xcstrings")]
        if table in DYNAMIC:
            continue
        if not iphone_built and rel(path).startswith(MODULES):
            continue
        for key, original in sorted(catalogs_in([os.path.dirname(rel(path))])[table][1].items()):
            if (path, key) not in used:
                problems.append((rel(path), 1, f"unused: '{original}' is in {table} but no code asks for it"))

    for source, line, message in sorted(problems):
        print(f"{source}:{line}: error: {message}")
        if os.environ.get("GITHUB_ACTIONS"):
            text = message.replace("%", "%25").replace("\n", "%0A")
            print(f"::error file={source},line={line}::{text}")

    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as summary:
            summary.write("### Strings\n\n")
            summary.write(f"{len(problems)} problems.\n" if problems else "Clean.\n")
            for source, line, message in sorted(problems)[:40]:
                summary.write(f"- `{source}:{line}` {message}\n")
            summary.write("\n")

    tables = sum(len(tables) for tables in asked.values())
    keys = sum(len(keys) for tables in asked.values() for keys in tables.values())
    print(f"{len(files)} stringsdata files, {tables} tables read, {keys} keys asked, {len(problems)} problems")
    return 1 if problems else 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    sys.exit(main(sys.argv[1]))
