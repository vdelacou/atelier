#!/usr/bin/env python3
"""Ask the public advisory databases about every exact pin the templates ship, npm and Maven.

An exact pin ("next": "16.4.2") never moves on install, so a pin that falls inside an advisory stays
there until someone notices: 16.4.2 sat in seven moderate Next.js advisories until `next build`
itself refused to run (2026-12-13). A caret range takes the patch on the next install and is not
read here.

npm: the pins come from the package.json blocks of the references and from the Next.js smoke fixture,
which must agree with them, and the npm advisory endpoint answers for them. It answers a Maven
coordinate with an empty 200, log4j-core 2.14.1 included (probed 2026-12-22), so it is never asked
about one.

Maven: the pins come from every xml block of java-quarkus.md (the canonical pom.xml, its plugins and
their own dependencies, google-java-format, the Quarkus delta), and OSV.dev answers for them. Only
the pins themselves: a BOM version (quarkus-bom) says nothing about the artifacts it manages, and
transitive dependencies are not read. A repository built from the templates scans those itself
(assets/audit-java.yml).

Only package names and versions leave this machine. Exit 0 when no pin has an advisory, 1 when one
does (each named with its severity, title and the range or the fixed version), 2 when a database
cannot be read or a pin cannot be parsed or resolved, never a pass.

  python3 scripts/check-pin-advisories.py             ask the live databases (canary.yml, weekly)
  python3 scripts/check-pin-advisories.py --selftest  prove it fails on an advisory, offline
"""
from __future__ import annotations

import contextlib
import io
import json
import re
import sys
import urllib.request
import xml.etree.ElementTree as ET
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

JAVA_SOURCE = ROOT / "skills/atelier/references/java-quarkus.md"
OSV = "https://api.osv.dev/v1/"
XML_BLOCK = re.compile(r"^[ \t]*```xml[^\n]*\n(.*?)^[ \t]*```", re.M | re.S)
PROPERTY = re.compile(r"\$\{([^}]+)\}")
EXACT = re.compile(r"\d[A-Za-z0-9._+-]*")
# A <version> with no <artifactId> beside it: the coordinate it stands for, or None for no artifact.
# Any other one is an error, so a new kind of pin is never skipped in silence.
BARE_VERSIONS = {"googleJavaFormat": "com.google.googlejavaformat:google-java-format",
                 "requireJavaVersion": None, "requireMavenVersion": None}
MAX_PAGES = 20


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
    print(f"check-pin-advisories: {len(query)} exact npm pin(s), no advisory")
    return 0


def local(element: ET.Element) -> str:
    return element.tag.rpartition("}")[2]


def resolve(value: str, properties: dict[str, str]) -> str:
    for _ in range(10):  # a property may name another; a cycle ends as unresolved
        value = PROPERTY.sub(lambda m: properties.get(m.group(1), m.group(0)), value)
    if PROPERTY.search(value):
        raise ValueError(f"unresolved property in {value}")
    return value


def maven_pins(text: str) -> dict[str, set[str]]:
    """Every exact Maven coordinate in the text's xml blocks; ValueError when one cannot be read."""
    # a block may be a whole pom or a fragment of one, so each gets a root of its own
    blocks = [ET.fromstring("<block>" + re.sub(r"<\?xml.*?\?>", "", body) + "</block>")
              for body in XML_BLOCK.findall(text)]
    properties: dict[str, str] = {}
    for block in blocks:
        for holder in [block, *(e for e in block.iter() if local(e) == "properties")]:
            for entry in holder:
                if len(entry) == 0 and entry.text and entry.text.strip():
                    value = entry.text.strip()
                    if properties.setdefault(local(entry), value) != value:
                        raise ValueError(f"property {local(entry)} has two values")
    found: dict[str, set[str]] = {}
    for element in (e for block in blocks for e in block.iter()):
        fields = {local(child): (child.text or "").strip() for child in element}
        kind = local(element)
        if "version" not in fields or kind == "project":
            continue
        if "artifactId" in fields:
            name = f"{fields.get('groupId', 'org.apache.maven.plugins')}:{fields['artifactId']}"
        elif kind in BARE_VERSIONS:
            name = BARE_VERSIONS[kind]
        else:
            raise ValueError(f"<{kind}> holds a version and no artifactId")
        if name is None:
            continue
        name, version = resolve(name, properties), resolve(fields["version"], properties)
        if not EXACT.fullmatch(version):
            raise ValueError(f"{name} has no exact version: {version!r}")
        found.setdefault(name, set()).add(version)
    return found


def fetch_json(url: str, body: dict | None = None):
    data = None if body is None else json.dumps(body).encode()
    request = urllib.request.Request(url, data=data, headers={"content-type": "application/json"})
    with urllib.request.urlopen(request, timeout=30) as answer:
        return json.load(answer)


def osv_hits(coordinates: list[tuple[str, str]], fetch) -> list[tuple[str, str, str]]:
    """(name, version, advisory id) for every hit, following each query's page token."""
    hits = []
    pending = [(name, version, None) for name, version in coordinates]
    for _ in range(MAX_PAGES):
        queries = [{"package": {"ecosystem": "Maven", "name": name}, "version": version,
                    **({"page_token": token} if token else {})} for name, version, token in pending]
        answer = fetch(OSV + "querybatch", {"queries": queries})
        results = answer.get("results") if isinstance(answer, dict) else None
        if not isinstance(results, list) or len(results) != len(pending):
            raise ValueError("unexpected shape: not one result per query")
        following = []
        for (name, version, _token), result in zip(pending, results):
            # {} is OSV's clean answer; any other key is an answer this script cannot judge
            if not isinstance(result, dict) or set(result) - {"vulns", "next_page_token"}:
                raise ValueError(f"unexpected shape: the result for {name}")
            vulns = result.get("vulns", [])
            if not isinstance(vulns, list) or not all(
                    isinstance(v, dict) and isinstance(v.get("id"), str) for v in vulns):
                raise ValueError(f"unexpected shape: the advisories for {name}")
            hits += [(name, version, v["id"]) for v in vulns]
            if result.get("next_page_token"):
                following.append((name, version, result["next_page_token"]))
        if not following:
            return hits
        pending = following
    raise ValueError(f"still paging after {MAX_PAGES} pages")


def osv_line(name: str, version: str, detail: dict) -> str:
    affected = [a for a in detail.get("affected", []) if a.get("package", {}).get("name") == name]
    # one advisory lists several release lines: prefer the fix of the line that holds this version
    affected = [a for a in affected if version in a.get("versions", [])] or affected
    fixed = sorted({event["fixed"] for a in affected for r in a.get("ranges", [])
                    for event in r.get("events", []) if "fixed" in event})
    severity = (detail.get("database_specific") or {}).get("severity") or next(
        (s.get("score") for s in detail.get("severity", [])), None) or "severity not given"
    return (f"  {name} {version}: {severity} {detail['id']} "
            f"{'fixed in ' + ', '.join(fixed) if fixed else 'no fixed version given'} "
            f"{detail.get('summary', '')}").rstrip()


def run_maven(text: str, fetch) -> int:
    try:
        found = maven_pins(text)
    except (ValueError, ET.ParseError) as error:
        print(f"check-pin-advisories: the Maven pins cannot be read: {error}", file=sys.stderr)
        return 2
    if not found:
        print("check-pin-advisories: no exact Maven pin found, so nothing was asked", file=sys.stderr)
        return 2
    coordinates = [(name, version) for name in sorted(found) for version in sorted(found[name])]
    try:
        lines = []
        for name, version, advisory in osv_hits(coordinates, fetch):
            detail = fetch(f"{OSV}vulns/{advisory}")
            if not isinstance(detail, dict) or detail.get("id") != advisory:
                raise ValueError(f"unexpected shape: the details of {advisory} ({name} {version})")
            lines.append(osv_line(name, version, detail))
    except Exception as error:  # a database that cannot be read is never a pass
        print(f"check-pin-advisories: OSV.dev gave no usable answer: {error}", file=sys.stderr)
        return 2
    if lines:
        print("check-pin-advisories: an exact Maven pin sits inside an advisory; move it to a fixed version:",
              file=sys.stderr)
        print("\n".join(lines), file=sys.stderr)
        return 1
    print(f"check-pin-advisories: {len(coordinates)} exact Maven pin(s), no advisory")
    return 0


MAVEN_SAMPLE = """
```xml
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0">
  <groupId>com.example</groupId><artifactId>app</artifactId><version>0.1.0</version>
  <properties><a.version>1.2.3</a.version><f.version>1.35.0</f.version></properties>
  <!-- <dependency><artifactId>old</artifactId><version>0.0.1</version></dependency> -->
  <build><plugins><plugin>
    <artifactId>maven-x-plugin</artifactId><version>3.0.0</version>
    <dependencies><dependency><groupId>g</groupId><artifactId>a</artifactId>
      <version>${a.version}</version></dependency></dependencies>
    <configuration><googleJavaFormat><version>${f.version}</version></googleJavaFormat>
      <requireJavaVersion><version>21</version></requireJavaVersion></configuration>
  </plugin></plugins></build>
</project>
```
```xml
<q.version>3.39.5</q.version>
<dependency><groupId>q</groupId><artifactId>bom</artifactId><version>${q.version}</version></dependency>
<dependency><groupId>q</groupId><artifactId>managed</artifactId></dependency>
```
"""


def maven_selftest() -> list[str]:
    failures = []
    wanted_pins = {"org.apache.maven.plugins:maven-x-plugin": {"3.0.0"}, "g:a": {"1.2.3"},
                   "com.google.googlejavaformat:google-java-format": {"1.35.0"}, "q:bom": {"3.39.5"}}
    if maven_pins(MAVEN_SAMPLE) != wanted_pins:
        failures.append(f"Maven pins read {maven_pins(MAVEN_SAMPLE)}, wanted {wanted_pins}")
    detail = {"id": "GHSA-1", "summary": "t", "database_specific": {"severity": "HIGH"}, "affected": [
        {"package": {"name": "g:a"}, "versions": ["1.2.3"], "ranges": [{"events": [{"fixed": "1.2.4"}]}]},
        {"package": {"name": "g:a"}, "versions": ["0.9"], "ranges": [{"events": [{"fixed": "0.9.1"}]}]}]}

    def osv(paged: bool = False, details=detail):
        def fetch(url, body=None):
            if body is None:
                return details
            results = []
            for query in body["queries"]:
                hit = query["package"] == {"ecosystem": "Maven", "name": "g:a"} and query["version"] == "1.2.3"
                if hit and paged and query.get("page_token") != "p2":
                    results.append({"next_page_token": "p2"})
                else:
                    results.append({"vulns": [{"id": "GHSA-1"}]} if hit else {})
            return {"results": results}
        return fetch

    def down(url, body=None):
        raise OSError("down")

    def clean(url, body=None):
        return {"results": [{} for _ in body["queries"]]}

    named = "g:a 1.2.3: HIGH GHSA-1 fixed in 1.2.4 t"
    unusable = "OSV.dev gave no usable answer: "
    cases = [
        ("a vulnerable Maven pin", MAVEN_SAMPLE, osv(), 1, named),
        ("a hit on the second page", MAVEN_SAMPLE, osv(paged=True), 1, named),
        ("clean Maven pins", MAVEN_SAMPLE, clean, 0, "4 exact Maven pin(s), no advisory"),
        ("OSV down", MAVEN_SAMPLE, down, 2, unusable + "down"),
        ("no results key", MAVEN_SAMPLE, lambda u, b=None: {}, 2, unusable + "unexpected shape"),
        ("fewer results than queries", MAVEN_SAMPLE, lambda u, b=None: {"results": [{}]}, 2, "one result per query"),
        ("a result that is an error", MAVEN_SAMPLE,
         lambda u, b=None: {"results": [{"error": "x"} for _ in b["queries"]]}, 2, "unexpected shape: the result"),
        ("details of another shape", MAVEN_SAMPLE, osv(details=[]), 2, "the details of GHSA-1"),
        ("a page token that never ends", MAVEN_SAMPLE,
         lambda u, b=None: {"results": [{"next_page_token": "p"} for _ in b["queries"]]}, 2, "still paging"),
        ("no Maven pin", "```xml\n<a/>\n```\n", clean, 2, "no exact Maven pin found"),
        ("an unresolved property", MAVEN_SAMPLE.replace("<a.version>1.2.3</a.version>", ""), clean, 2,
         "unresolved property in ${a.version}"),
        ("a range", MAVEN_SAMPLE.replace("1.2.3", "[1.2,2)"), clean, 2, "no exact version"),
        ("an unknown bare version", MAVEN_SAMPLE.replace("googleJavaFormat", "newTool"), clean, 2, "<newTool> holds"),
        ("broken xml", MAVEN_SAMPLE.replace("</project>", ""), clean, 2, "cannot be read"),
    ]
    for name, text, fetch, wanted, message in cases:
        said = io.StringIO()
        with contextlib.redirect_stdout(said), contextlib.redirect_stderr(said):
            got = run_maven(text, fetch)
        if got != wanted or message not in said.getvalue():
            failures.append(f"{name}: exit {got}, wanted {wanted} and {message!r}, said {said.getvalue()!r}")
    return failures


def selftest() -> int:
    failures = maven_selftest()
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
    npm = run([path.read_text(encoding="utf-8") for path in SOURCES], ask)
    maven = run_maven(JAVA_SOURCE.read_text(encoding="utf-8"), fetch_json)
    return max(npm, maven)  # both halves always report; an unread database outranks a finding


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
