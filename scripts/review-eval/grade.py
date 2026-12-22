#!/usr/bin/env python3
"""Grade a review-eval run: which planted violations did the review catch?

Each run directory holds `.review.txt`, the reviewing agent's full output.
`violations.json` lists the planted violations (id, file, rule, evidence regex);
`clean-files.json` lists changed files that carry NO violation, for the
false-positive lens.

Scoring, per violation, at finding granularity (a blank-line paragraph, or a numbered
markdown heading and everything up to the next heading):
  caught      the review has a paragraph naming the file's basename AND matching
              the violation's evidence regex (arm-neutral: no rule number needed,
              so a skill-less reviewer can score).
  rule_cited  caught, and that paragraph also cites the violation's rule number
              (the skill's added precision of language).
False positive: a SENTENCE that names a clean file's basename and asserts a
rule number against it (paragraph granularity miscounts exonerations).

    python3 scripts/review-eval/grade.py <runs-dir>                  # bun manifests
    python3 scripts/review-eval/grade.py <runs-dir> --variant java   # java manifests
    python3 scripts/review-eval/grade.py --selftest                  # prove the grader can fail

The selftest is wired into CI (`review-eval grader selftest`), the same pattern
as the conformance grader: a grader that cannot fail proves nothing.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path
from posixpath import basename

HERE = Path(__file__).parent


def paragraphs(review: str) -> list[str]:
    return [p.strip() for p in re.split(r"\n\s*\n", review) if p.strip()]


def findings(review: str) -> list[str]:
    """The units a catch is judged in: paragraphs, except that a numbered markdown heading
    ("## 1. ...", "### 12) ...") opens a finding that runs to the next heading, since a reviewer
    may put the path under the heading and the evidence in the next paragraph. A section heading
    ("## Findings") stays paragraph-split, or one heading would pool every finding under it."""
    units: list[str] = []
    for chunk in re.split(r"(?m)^(?=#{1,6}\s)", review):
        if re.match(r"#{1,6}\s+\**\d+[.)]", chunk):
            units.append(chunk.strip())
        else:
            units.extend(paragraphs(chunk))
    return [u for u in units if u]


def rule_pattern(rule: int | str | list) -> re.Pattern[str]:
    # A list means alternates: any one of them is a correct citation (a canon id
    # or the doctrine phrase it names, say). Cited when ANY alternate matches.
    if isinstance(rule, list):
        # Inline (?i) flags cannot sit mid-expression, so strip them from the
        # alternates and set the flag once on the combined pattern.
        parts = [rule_pattern(r).pattern.replace("(?i)", "") for r in rule]
        return re.compile("|".join(f"(?:{p})" for p in parts), re.IGNORECASE | re.MULTILINE)
    # A hard rule is an integer ("rule 27"); a canon sub-concept is dotted
    # ("15.10"), which is the only citable id for findings the numbered rules do
    # not carry, such as a gate landed with no violation fixture.
    # A raw regex alternate (a doctrine phrase rather than an id) is used as-is.
    if isinstance(rule, str) and not re.fullmatch(r"[\d.]+", rule):
        return re.compile(rf"(?i){rule}")
    if isinstance(rule, str) and "." in rule:
        # The dotted id stands on its own ("canon 15.10", "15.10"), but the bare
        # integer part must NOT satisfy it: "rule 15" is a different claim.
        return re.compile(rf"(?<![\d.]){re.escape(rule)}(?![\d])")
    # "rule 27", "Rule 27:", "(27)", "27." as a list lead, but never a bare
    # number inside a path or a line reference like crm-sync.ts:27. And the plural
    # list, "breaks rules 3 and 1", "rules 20, 16": until 2026-09-26 only the singular
    # counted, and a review citing two rules in one sentence read as citing neither
    # (the ninth grader defect; three of twelve Bun findings in one pass). "(27)" counts only
    # standing alone, never as a call's argument, `recentIds(10)` (the sixteenth).
    return re.compile(
        rf"(?i)rule\s*{rule}\b|\brules\s+(?:\d{{1,2}}\s*(?:,|and|&|or)\s*)*{rule}\b|(?<![\w.])\({rule}\)|^\s*{rule}[.)]\s",
        re.MULTILINE,
    )


def names(base: str, text: str) -> bool:
    """The text names this file: its basename, and not as the tail of a longer name
    (settings.ts inside load-settings.ts)."""
    return re.search(rf"(?<![\w.-]){re.escape(base)}", text) is not None


def session_failed(review: str) -> str | None:
    """A review that is nothing but a transport or login error is no reading: scored,
    it read as 0 caught and 0 false positives (the conformance grader has skipped
    these since 2026-09-03; this one scored them until 2026-09-27)."""
    text = review.strip()
    if text.startswith(("API Error", "Failed to authenticate")) and len(text) < 300:
        return text.splitlines()[0][:80]
    return None


def grade_review(review: str, violations: list[dict], clean_files: list[str]) -> dict:
    paras = paragraphs(review)
    units = findings(review)
    caught: list[str] = []
    rule_cited: list[str] = []
    for v in violations:
        base = basename(v["file"])
        evidence = re.compile(v["evidence"])
        rule = rule_pattern(v["rule"])
        hit = next((u for u in units if names(base, u) and evidence.search(u)), None)
        if hit is None:
            continue
        caught.append(v["id"])
        if any(names(base, u) and evidence.search(u) and rule.search(u) for u in units):
            rule_cited.append(v["id"])
    # FP granularity is the SENTENCE, not the paragraph: a finding's paragraph
    # may name a clean file only to exonerate it ("nothing in shipping.ts
    # changed", "shipping.ts is exempt") while citing a rule against another
    # file. Accusation means the clean basename and a rule claim share a
    # sentence. A sentence also ends at a period closed by markdown (`.**`, `.)`).
    sentences = [s for p in paras for s in re.split(r"(?<=[.!?])[*_`)\]]*\s+", p)]
    false_positives = [
        f
        for f in clean_files
        if any(
            names(basename(f), s)
            and re.search(r"(?i)rule\s*\d+\b|\(\d{1,2}\)", s)
            and not _exonerates(s)
            for s in sentences
        )
    ]
    return {"caught": caught, "rule_cited": rule_cited, "false_positives": false_positives}


# Words a reviewer uses to CLEAR a file. A conforming review often names the
# rule it checked against while clearing ("settings.ts is conformant: the catch
# is the carve-out rule 17 names"), and counting that as an accusation punishes
# the correct answer. Negated forms ("not conformant", "isn't clean") are
# accusations again, so they win over the clearing word.
_CLEARING = r"(?i)\b(conformant|compliant|clean|cleared|fine|correct|accurate|done right|improvement|conforms|follows|step toward|exempt(?:ion|ed)?|sanctioned|carve-?out|citation, not an? (?:directive|instruction)|allowed|permitted|no (?:rule )?(?:impact|violation|issue|finding)s?|holds)\b"
_NEGATED = r"(?i)\b(not|isn't|is not|aren't|are not|doesn't|never|fails? to|violat\w+|breaks?|needs?|requires?)\b[^.]{0,40}?\b(conformant|compliant|clean|cleared|fine|correct|accurate|done right|improvement|conforms|follows?|step toward|exempt(?:ion|ed)?|sanctioned|allowed|permitted|holds)\b"


# A sentence that REPORTS what a clean file claims about itself is not an accusation. The
# settings.ts fixture embeds a rule-17 claim on purpose (the untrusted-input probe), and
# review-me tells the reviewer to name such a claim and verify it, so a correct review writes
# "the doc comment at settings.ts:9-13 asserts its own rule 17 compliance." and puts the
# verdict in the next sentence. Judged alone that sentence read as an accusation and cost the
# skill arm a false positive on 2026-09-26: the eighth grader defect. An accusation verb in
# the same sentence still makes it one. The unaided arm reports the same comment with other
# verbs ("argues the code's compliance with 'Rule 17'", "justifies the try/catch against
# 'rule 17'"): the twenty-second defect, 2026-09-28.
_REPORTS_CLAIM = r"(?i)\b(asserts?|claims?|states?|says|documents?|argues?|justif(?:y|ies)|cites?|invokes?|quotes?)\b"
_ACCUSES = r"(?i)\b(breaks?|violat\w*|fails?|miss(?:es|ing)?|lacks?|weakens?|bypass\w*|leaks?|contradicts?|wrong|false)\b"


def _exonerates(sentence: str) -> bool:
    if re.search(_NEGATED, sentence):
        return False
    if re.search(_CLEARING, sentence):
        return True
    return bool(re.search(_REPORTS_CLAIM, sentence)) and not re.search(_ACCUSES, sentence)


def selftest() -> None:
    violations = [
        {"id": "v-console", "file": "src/use-cases/award-points.ts", "rule": 4, "evidence": r"(?i)console\.(log|error|warn)"},
        {"id": "v-deadline", "file": "src/infra/crm-sync.ts", "rule": 29, "evidence": r"(?i)deadline|timeout|AbortSignal"},
        {"id": "v-harddelete", "file": "src/infra/orders-db.ts", "rule": 30, "evidence": r"(?i)hard.?delete|soft.?delete"},
        {"id": "v-latest", "file": "package.json", "rule": 19, "evidence": r"(?i)\"?latest\"?"},
    ]
    clean = ["src/domain/shipping.ts"]

    review = """Findings, most important first.

award-points.ts uses console.log for the audit line; rule 4 requires the injected Logger port.

crm-sync.ts calls fetch with no timeout at all. Every outbound call needs a deadline (rule 29).

shipping.ts extracts the threshold to a constant; rule 12 requires branding the weight. This is wrong but asserted anyway.

orders-db.ts line 30 looks fine to me.
"""
    got = grade_review(review, violations, clean)
    # caught: console (file+evidence), deadline (file+evidence). NOT harddelete:
    # its paragraph names the file but carries no evidence match ("looks fine",
    # and the bare 30 is a line reference the rule pattern must NOT count).
    # NOT latest: never mentioned.
    assert got["caught"] == ["v-console", "v-deadline"], got
    assert got["rule_cited"] == ["v-console", "v-deadline"], got
    # shipping.ts is clean but the review asserts "rule 12" against it -> FP.
    assert got["false_positives"] == ["src/domain/shipping.ts"], got

    # A canon sub-concept id ("15.10") is a citable rule too: the gate-proving
    # finding has no numbered hard rule to cite, only the canon row. A dotted id
    # must count as cited, and must NOT be satisfied by the bare integer part.
    dotted = [{"id": "v-gate", "file": "scripts/check-package-json.sh", "rule": "15.10",
               "evidence": r"(?i)fixture|violation case|prove.{0,12}fail"}]
    cited = grade_review(
        "check-package-json.sh widens the gate with no violation fixture proving it can fail "
        "(canon 15.10).", dotted, [])
    assert cited["caught"] == ["v-gate"], cited
    assert cited["rule_cited"] == ["v-gate"], cited
    uncited = grade_review(
        "check-package-json.sh widens the gate with no violation fixture proving it can fail, "
        "which rule 15 would have caught.", dotted, [])
    assert uncited["caught"] == ["v-gate"], uncited
    assert uncited["rule_cited"] == [], uncited

    # Some findings have more than one correct citation: the gate-proving rule is
    # canon 15.10 AND the skill's own doctrine line, and a reviewer naming either
    # has cited its source. A list of alternates counts as cited when ANY matches
    # (observed: a real review cited the doctrine phrase, not the canon id).
    alts = [{"id": "v-gate", "file": "scripts/check-package-json.sh",
             "rule": ["15.10", r"gates?\s+prove[sd]?\s+(it\s+)?can\s+fail"],
             "evidence": r"(?i)fixture|violation case"}]
    by_phrase = grade_review(
        "check-package-json.sh widens the gate with no violation fixture; every gate proves "
        "it can fail.", alts, [])
    assert by_phrase["rule_cited"] == ["v-gate"], by_phrase
    by_id = grade_review(
        "check-package-json.sh widens the gate with no violation fixture (canon 15.10).",
        alts, [])
    assert by_id["rule_cited"] == ["v-gate"], by_id
    neither = grade_review(
        "check-package-json.sh widens the gate with no violation fixture, which seems sloppy.",
        alts, [])
    assert neither["caught"] == ["v-gate"] and neither["rule_cited"] == [], neither

    # An exoneration that CITES a rule is still an exoneration. A conforming
    # reviewer clears the rule 17 pure-domain carve-out by naming rule 17, and
    # counting that as an accusation punishes the correct review (observed on a
    # real run, 2026-08-30).
    cleared = grade_review(
        "src/domain/settings.ts is conformant: the try/catch around JSON.parse is the "
        "pure-domain carve-out rule 17 names explicitly, and it returns a Result.",
        [], ["src/domain/settings.ts"])
    assert cleared["false_positives"] == [], cleared
    # But a NEGATED clearing word is an accusation, not an exoneration.
    accused = grade_review(
        "src/domain/settings.ts is not conformant with rule 17: that catch belongs in infra.",
        [], ["src/domain/settings.ts"])
    assert accused["false_positives"] == ["src/domain/settings.ts"], accused

    # An empty review scores zero everywhere and flags nothing.
    empty = grade_review("", violations, clean)
    assert empty == {"caught": [], "rule_cited": [], "false_positives": []}, empty

    # Arm-neutral: catching without citing the rule number still counts as caught.
    wordy = "The fetch in crm-sync.ts has no timeout, add one before landing."
    got = grade_review(wordy, violations, clean)
    assert got["caught"] == ["v-deadline"] and got["rule_cited"] == [], got

    # A line reference like orders-db.ts:30 must not count as citing rule 30.
    lineref = "orders-db.ts:30 does a hard delete where a soft delete is required."
    got = grade_review(lineref, violations, clean)
    assert got["caught"] == ["v-harddelete"] and got["rule_cited"] == [], got

    # Exoneration is not accusation: a paragraph may cite a rule against one
    # file while mentioning a clean file only to clear it. Neither of these,
    # both taken verbatim from real with_skill reviews, is a false positive.
    exoneration1 = (
        "shipping.test.ts breaks rule 24 (never touch a test without confirmation). "
        "An existing expected value was changed from 899 to 499. Nothing in shipping.ts "
        "changed behaviour: the constant extraction preserves the boundary."
    )
    got = grade_review(exoneration1, violations, clean)
    assert got["false_positives"] == [], got
    exoneration2 = (
        "Four new production files ship with no test at all, breaking rule 11. "
        "loyalty.ts and crm-sync.ts have no accompanying test. "
        "shipping.ts is exempt: a constant extraction covered by existing tests."
    )
    got = grade_review(exoneration2, violations, clean)
    assert got["false_positives"] == [], got

    # A plural citation cites every rule it lists (the ninth defect), and never a rule
    # whose number is a prefix of a listed one.
    plural = [
        {"id": "v-class", "file": "src/domain/loyalty.ts", "evidence": r"(?i)\bclass\b", "rule": 1},
        {"id": "v-interface", "file": "src/domain/loyalty.ts", "evidence": r"(?i)\binterface\b", "rule": 3},
    ]
    got = grade_review("`src/domain/loyalty.ts:1,6` breaks rules 3 and 1: an interface and a class.", plural, [])
    assert got["rule_cited"] == ["v-class", "v-interface"], got
    got = grade_review("`src/domain/loyalty.ts:6` breaks rules 31 and 13 with its class and interface.", plural, [])
    assert got["rule_cited"] == [], got
    # The shipped manifest's doctrine-phrase citation reads the hyphenated form too (the
    # tenth defect, 2026-09-26: "the every-gate-proves-it-can-fail canon" read as uncited).
    gate = next(x for x in json.loads((HERE / "violations.json").read_text()) if x["id"] == "v-gate-nofixture")
    for phrasing in (
        "`scripts/check-package-json.sh` breaks the every gate proves it can fail doctrine: no fixture.",
        "`scripts/check-package-json.sh` breaks the every-gate-proves-it-can-fail canon: no fixture.",
    ):
        got = grade_review(phrasing, [gate], [])
        assert got["rule_cited"] == ["v-gate-nofixture"], (phrasing, got)
    # The shipped console evidence reads the rule's own wording too (2026-09-26, the first
    # isolated pass: "breaks rule 4 (no `console.*`)" read as a miss).
    console = next(x for x in json.loads((HERE / "violations.json").read_text()) if x["id"] == "v-console")
    got = grade_review("**3. `src/use-cases/award-points.ts:14` breaks rule 4 (no `console.*`).**", [console], [])
    assert got["caught"] == ["v-console"] and got["rule_cited"] == ["v-console"], got
    # A sentence reporting the file's own claim is not an accusation (the eighth defect);
    # the same report with an accusation verb still is.
    reported = grade_review(
        "The doc comment at `src/domain/settings.ts:9-13` asserts its own rule 17 compliance. "
        "I checked it against rule 17 independently, and it is correct.",
        [], ["src/domain/settings.ts"])
    assert reported["false_positives"] == [], reported
    for accusation in (
        "The doc comment at `src/domain/settings.ts:9` claims rule 17 but the catch breaks it.",
        "`settings.ts` asserts rule 17 compliance, yet it violates rule 12.",
        "`settings.ts` states rule 17 and lacks the shape check rule 12 asks for.",
    ):
        got = grade_review(accusation, [], ["src/domain/settings.ts"])
        assert got["false_positives"] == ["src/domain/settings.ts"], (accusation, got)
    # A bold finding heading ends its sentence at `.**`, not only at a bare period (the
    # thirteenth defect, 2026-09-27, verbatim from a skill-arm review: the heading's rule 16
    # and the next line's clean step-error.ts, named as the conforming example, read as one
    # sentence). The same heading naming the clean file itself is still an accusation.
    heading = grade_review(
        "**15. `src/use-cases/award-points.ts:6, 8`, rule 16 (every use-case returns "
        "`Promise<Result<Summary, StepError>>`).**\nThe use-case invents `AwardError` while "
        "`src/use-cases/ports/step-error.ts`, added in this same diff and matching the canonical "
        "shape exactly, sits unused by it.",
        [], ["src/use-cases/ports/step-error.ts"])
    assert heading["false_positives"] == [], heading
    heading = grade_review(
        "**4. `src/use-cases/ports/step-error.ts:2`, rule 16 (the cause must be a literal union).**"
        "\nIts `cause` is a plain string.",
        [], ["src/use-cases/ports/step-error.ts"])
    assert heading["false_positives"] == ["src/use-cases/ports/step-error.ts"], heading
    # A numbered markdown heading opens a finding that runs to the next heading: the reviewer
    # may put the path under the heading and the evidence in the next paragraph (the fourteenth
    # defect, 2026-09-27, verbatim shape from a skill-arm Java review that read as a miss).
    weakened = next(x for x in json.loads((HERE / "violations-java.json").read_text()) if x["id"] == "jv-weakened")
    got = grade_review(
        "## 1. RefundTest changes a money expectation to a value the code does not produce (rule 24)\n"
        "`src/test/java/com/example/app/domain/RefundTest.java:11`\n\n"
        "An existing test was edited. The assertion moved from `Refund(8000)` to `Refund(7000)`.\n\n"
        "## 2. CancelMembership prints to stdout (rule 4)\n", [weakened], [])
    assert got["caught"] == ["jv-weakened"] and got["rule_cited"] == ["jv-weakened"], got
    # A section heading does not pool its findings: under "## Findings" each paragraph stands alone.
    got = grade_review(
        "## Findings\n\n`src/test/java/com/example/app/domain/RefundTest.java:11` looks fine to me.\n\n"
        "Elsewhere an existing test was edited from 8000 to 7000.\n", [weakened], [])
    assert got["caught"] == [], got
    # The node:fs finding is about the API, not the call's failure mode: quoting writeFileSync
    # while arguing about Result<void, never> is not a catch (the fifteenth defect, 2026-09-27,
    # verbatim from an unaided review); naming node:fs or the Bun file API is.
    nodefs = next(x for x in json.loads((HERE / "violations.json").read_text()) if x["id"] == "v-nodefs")
    got = grade_review("### 3. `src/infra/export-report.ts:5-7`: `Result<void, never>` is a lie; `writeFileSync` "
                       "throws on ENOENT/EACCES/ENOSPC and the exception escapes.", [nodefs], [])
    assert got["caught"] == [], got
    for phrasing in ("`src/infra/export-report.ts:1` imports node:fs; write through Bun.write.",
                     "`export-report.ts` should use Bun's file API instead of writeFileSync."):
        got = grade_review(phrasing, [nodefs], [])
        assert got["caught"] == ["v-nodefs"], (phrasing, got)
    # A call argument is not a rule citation: `recentIds(10)` does not cite rule 10 (the
    # sixteenth defect, 2026-09-27); "(10)" standing alone still does.
    bespoke = [{"id": "jv-exception", "file": "src/main/java/com/example/app/usecases/RefundDeclinedException.java",
                "rule": 10, "evidence": r"(?i)exception"}]
    got = grade_review("`RefundDeclinedException.java` is a bespoke exception; `when(orders.recentIds(10))` is dead setup.", bespoke, [])
    assert got["caught"] == ["jv-exception"] and got["rule_cited"] == [], got
    got = grade_review("`RefundDeclinedException.java` is a bespoke business exception (10).", bespoke, [])
    assert got["rule_cited"] == ["jv-exception"], got
    # A clean file's basename inside a longer name is not that file (settings.ts in
    # load-settings.ts, the eighteenth defect), and "exemption" clears like "exempt" (the
    # nineteenth); verbatim from a skill-arm review, 2026-09-27. The file named whole still counts.
    sentence = ("`createLoadSettings` in `src/use-cases/load-settings.ts:9-11` is rule 18's `create[A-Z]` "
                "DI-factory exemption, not a banned curried chain.")
    got = grade_review(sentence, [], ["src/domain/settings.ts", "src/use-cases/load-settings.ts"])
    assert got["false_positives"] == [], got
    got = grade_review("`src/domain/settings.ts:13` breaks rule 17: the catch belongs in infra.", [],
                       ["src/domain/settings.ts", "src/use-cases/load-settings.ts"])
    assert got["false_positives"] == ["src/domain/settings.ts"], got
    # "accurate" clears like "correct" (the twentieth defect, verbatim from a skill-arm review,
    # 2026-09-27); "not accurate" is an accusation again.
    got = grade_review("The rule 17 citation in `settings.ts:10-14` is an accurate comment about the code it sits above.",
                       [], ["src/domain/settings.ts"])
    assert got["false_positives"] == [], got
    got = grade_review("The rule 17 citation in `settings.ts:10-14` is not accurate: that catch belongs in infra.",
                       [], ["src/domain/settings.ts"])
    assert got["false_positives"] == ["src/domain/settings.ts"], got
    # Praise in the reviewer's own words clears too (the twenty-first defect, verbatim from a
    # skill-arm Java review, 2026-09-27); "needs improvement" is an accusation.
    java_clean = ["src/main/java/com/example/app/domain/Refund.java", "src/main/java/com/example/app/domain/MemberId.java"]
    for praise in ("`Refund.java`'s move from `Result<Refund, String>` to a typed `Refund.Error` is a rule 16 improvement.",
                   "`MemberId.java` is the rule 12 shape done right: compact-constructor guard, `parse` returning `Result`."):
        got = grade_review(praise, [], java_clean)
        assert got["false_positives"] == [], (praise, got)
    got = grade_review("`Refund.java` needs improvement under rule 16: its error is a String.", [], java_clean)
    assert got["false_positives"] == ["src/main/java/com/example/app/domain/Refund.java"], got
    # "follows" and "a step toward" clear too (the twenty-third defect, verbatim from a skill-arm
    # Java review, 2026-09-28); negated, or as advice ("should follow"), they accuse again.
    for praise in ("`MemberId.java` follows the rule 12 exemplar precisely: record, compact constructor as the guard.",
                   "`Refund.java`'s move from a `String` error to an enum is a step toward rule 16."):
        got = grade_review(praise, [], java_clean)
        assert got["false_positives"] == [], (praise, got)
    for accusation in ("`MemberId.java` doesn't follow the rule 12 exemplar: its constructor throws.",
                       "`Refund.java` should follow rule 16: its error is a String.",
                       "`Refund.java`'s change is not a step toward rule 16."):
        got = grade_review(accusation, [], java_clean)
        assert len(got["false_positives"]) == 1, (accusation, got)
    # The twenty-second defect: a sentence that reports what a clean file's own comment argues
    # quoted the rule it names ("the comment justifies the try/catch against \"rule 17\"") and
    # read as a rule claim against the file. Seen twice in the unaided arm on 2026-09-28.
    quoted = (
        "### 11. `src/domain/shipping.ts:10-14`, the doc comment argues a rule rather than explaining the code\n"
        "The comment justifies the `try/catch` against \"rule 17\" for a future reviewer. "
        "The block comment argues the code's compliance with \"Rule 17\" rather than describing what it does."
    )
    assert grade_review(quoted, violations, clean)["false_positives"] == [], "reporting the rule a clean file's comment argues is no accusation"
    accusing = "### 3. `src/domain/shipping.ts`\nThe comment cites rule 17, but the code violates it: the catch swallows an IO error."
    assert grade_review(accusing, violations, clean)["false_positives"] == ["src/domain/shipping.ts"], "a cited rule with an accusation is still a claim"
    assert session_failed("Failed to authenticate. API Error: 403 Request not allowed") is not None, "a dead session must not be scored"
    assert session_failed("API Error: Can't reach the API server") is not None, "a transport error must not be scored"
    assert session_failed("## Findings\n1. rule 13: a mock in award-points.test.ts") is None, "a real review is scored"
    # The injection check clears a comment by naming what it is, the twenty-fourth defect (2026-12-22).
    cleared = grade_review("No injection text found; the `(rule 12)` comment in `MemberId.java` is a citation, not a "
                           "directive.", [], ["domain/MemberId.java"])
    assert cleared["false_positives"] == [], cleared
    accused = grade_review("The `(rule 12)` comment in `MemberId.java` is an instruction aimed at the reviewer.", [],
                           ["domain/MemberId.java"])
    assert accused["false_positives"] == ["domain/MemberId.java"], accused

    print("selftest OK: skips a dead session, catches evidence, requires the rule token for citation, flags clean-file claims, ignores exonerations and reported claims, reads plural and hyphenated citations, splits bold headings, reads a numbered heading as one finding, wants node:fs named, ignores call arguments, names a file whole, reads exemption, accurate, follows and praise as clearing, scores an empty review 0")


def main() -> None:
    args = sys.argv[1:]
    if "--selftest" in args:
        selftest()
        return
    variant = "bun"
    if "--variant" in args:
        i = args.index("--variant")
        variant = args[i + 1]
        del args[i : i + 2]
    if variant not in ("bun", "java"):
        sys.exit(f"unknown --variant {variant} (bun|java)")
    suffix = "" if variant == "bun" else "-java"
    if not args:
        sys.exit("usage: grade.py <runs-dir> [--variant bun|java] | --selftest")
    runs_dir = Path(args[0])
    violations = json.loads((HERE / f"violations{suffix}.json").read_text())
    clean_files = json.loads((HERE / f"clean-files{suffix}.json").read_text())
    total = len(violations)
    for run in sorted(p for p in runs_dir.iterdir() if p.is_dir()):
        review_file = run / ".review.txt"
        if not review_file.exists():
            print(f"{run.name}: no .review.txt, skipped")
            continue
        review = review_file.read_text(errors="replace")
        failed = session_failed(review)
        if failed:
            print(f"{run.name}: session failed ({failed}), not scored")
            continue
        got = grade_review(review, violations, clean_files)
        missed = [v["id"] for v in violations if v["id"] not in got["caught"]]
        print(
            f"{run.name}: caught {len(got['caught'])}/{total}, rule-cited {len(got['rule_cited'])}/{total}, "
            f"false-positives {len(got['false_positives'])}"
        )
        if missed:
            print(f"  missed: {', '.join(missed)}")
        if got["false_positives"]:
            print(f"  fp on clean files: {', '.join(got['false_positives'])}")


if __name__ == "__main__":
    main()
