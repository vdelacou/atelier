#!/usr/bin/env python3
"""Ask the npm advisory database about every exact pin the templates ship.

An exact pin ("next": "16.4.2") never moves on install, so a pin that falls inside an advisory stays
there until someone notices: 16.4.2 sat in seven moderate Next.js advisories until `next build`
itself refused to run (2026-12-13). A caret range takes the patch on the next install and is not
read here.

The pins come from the package.json blocks of the references and from the Next.js smoke fixture,
which must agree with them. The Java pins (the canonical pom.xml and the Quarkus delta in
java-quarkus.md) are NOT checked: this endpoint knows npm only, and it answers a Maven coordinate
with an empty 200, log4j-core 2.14.1 included (probed 2026-12-22), so asking it would always pass.
A repository built from them has its own scan, assets/audit-java.yml. Exit 0 when no pin has an advisory, 1 when one does (each named with its
severity, range and title), 2 when the database cannot be read, never a pass.

  python3 scripts/check-pin-advisories.py             ask the live database (canary.yml, weekly)
  python3 scripts/check-pin-advisories.py --selftest  prove it fails on an advisory, offline
"""
from __future__ import annotations

import json
import re
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCES = [
    ROOT / "skills/atelier/references/nextjs-monorepo.md",
    ROOT / "skills/atelier/references/bun-typescript.md",
    ROOT / "scripts/smoke-test-next.sh",
]
URL = "https://registry.npmjs.org/-/npm/v1/security/advisories/bulk"
PIN = re.compile(r'"(@?[a-z0-9][a-z0-9._/-]*)":\s*"(\d+\.\d+\.\d+)"')
NOT_PACKAGES = {"version"}


def pins(texts: list[str]) -> dict[str, set[str]]:
    found: dict[str, set[str]] = {}
    for text in texts:
        for name, version in PIN.findall(text):
            if name not in NOT_PACKAGES:
                found.setdefault(name, set()).add(version)
    return found


def ask(query: dict[str, list[str]]) -> dict:
    body = json.dumps(query).encode()
    request = urllib.request.Request(URL, data=body, headers={"content-type": "application/json"})
    with urllib.request.urlopen(request, timeout=30) as answer:
        return json.load(answer)


def findings(query: dict[str, list[str]], answer: dict) -> list[str]:
    lines = []
    for name, advisories in sorted(answer.items()):
        for advisory in advisories:
            lines.append(f"  {name} {','.join(query.get(name, []))}: {advisory.get('severity')} "
                         f"{advisory.get('vulnerable_versions')} {advisory.get('title')}")
    return lines


def run(texts: list[str], asker) -> int:
    found = pins(texts)
    if not found:
        print("check-pin-advisories: no exact pin found, so nothing was asked", file=sys.stderr)
        return 2
    query = {name: sorted(versions) for name, versions in found.items()}
    try:
        answer = asker(query)
    except Exception as error:  # a database that cannot be read is never a pass
        print(f"check-pin-advisories: the advisory database did not answer: {error}", file=sys.stderr)
        return 2
    lines = findings(query, answer)
    if lines:
        print("check-pin-advisories: an exact pin sits inside an advisory; move it past the range:",
              file=sys.stderr)
        print("\n".join(lines), file=sys.stderr)
        return 1
    print(f"check-pin-advisories: {len(query)} exact npm pin(s), no advisory (Maven pins are not checked)")
    return 0


def selftest() -> int:
    failures = []
    sample = '{ "version": "0.1.0", "next": "16.4.2", "react": "19.2.3", "x": "^1.2.3" }'
    seen = pins([sample])
    if seen != {"next": {"16.4.2"}, "react": {"19.2.3"}}:
        failures.append(f"pins read {seen}, wanted next and react alone (no version field, no range)")
    hit = {"next": [{"severity": "moderate", "vulnerable_versions": ">=16.0.0 <=16.4.4", "title": "t"}]}
    cases = [
        ("an advisory on a pin", [sample], lambda q: hit, 1),
        ("no advisory", [sample], lambda q: {}, 0),
        ("a database that does not answer", [sample], lambda q: (_ for _ in ()).throw(OSError("down")), 2),
        ("no pin at all", ['"x": "^1.2.3"'], lambda q: {}, 2),
    ]
    for name, texts, asker, wanted in cases:
        got = run(texts, asker)
        if got != wanted:
            failures.append(f"{name}: exit {got}, wanted {wanted}")
    if failures:
        print("selftest FAIL:\n  " + "\n  ".join(failures), file=sys.stderr)
        return 1
    print("check-pin-advisories selftest: ok")
    return 0


def main(argv: list[str]) -> int:
    if argv == ["--selftest"]:
        return selftest()
    if argv:
        print("usage: check-pin-advisories.py [--selftest]", file=sys.stderr)
        return 2
    return run([path.read_text(encoding="utf-8") for path in SOURCES], ask)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
