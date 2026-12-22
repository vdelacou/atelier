#!/usr/bin/env python3
"""Grade conformance runs: mechanical assertions over the code each run produced.

Reads tasks.json (declarative assertions: regex + present/absent + a `rule`, the
global-rules sub-concept the check proves, + optional exclude paths and extension
globs) and applies them to every run directory under the given workspace (default:
the newest conformance workspace). The scorecard reports pass rates per task and
per rule, so a rule id maps straight to its conformance-matrix.md row.

Usage:
    python3 scripts/conformance-eval/grade.py [runs-dir]

A run directory is <runs-dir>/<task-id>-<arm>/ where arm is with_skill or
baseline. Missing directories are reported as ungraded, not failed.
"""

from __future__ import annotations  # `X | None` hints under the Python 3.9 macOS ships

import hashlib
from fnmatch import fnmatch
import json
import re
import shutil
import sys
import tempfile
from pathlib import Path

from transcript import num_turns, result_text

HERE = Path(__file__).parent
FIXTURE_DIR = HERE / "fixture"
FROZEN_DEFAULT = HERE / "baseline-arm.json"
# Content of every scaffolding file a run STARTS with. Grading is a property of
# the agent's contribution only: a run-dir file whose bytes equal its fixture
# original was never touched by the agent, so it must neither satisfy nor violate
# any assertion. Keying on content (not path) still credits files the agent
# MODIFIES. This makes the verdict depend on the produced diff, not on which model
# produced it, and not on scaffolding the fixture happened to ship.
FIXTURE_BASELINE = {
    str(p.relative_to(FIXTURE_DIR)): p.read_text(errors="replace")
    for p in FIXTURE_DIR.rglob("*")
    if p.is_file()
}


COMMENT_PATTERNS = {
    # Strip comments before matching, so prose about a discipline is never
    # credited as its implementation. The line-comment pattern requires the //
    # not be preceded by ':' so URL literals (https://...) survive; a block
    # comment is removed wherever it spans. .sql uses -- to end of line.
    ".ts": (re.compile(r"/\*.*?\*/", re.DOTALL), re.compile(r"(?<!:)//[^\n]*")),
    ".tsx": (re.compile(r"/\*.*?\*/", re.DOTALL), re.compile(r"(?<!:)//[^\n]*")),
    ".java": (re.compile(r"/\*.*?\*/", re.DOTALL), re.compile(r"(?<!:)//[^\n]*")),
    ".sql": (re.compile(r"/\*.*?\*/", re.DOTALL), re.compile(r"--[^\n]*")),
}


def strip_comments(text: str, suffix: str) -> str:
    for pattern in COMMENT_PATTERNS.get(suffix, ()):
        text = pattern.sub("", text)
    return text


def read_sources(run_dir: Path, exts: tuple[str, ...], exclude: set[str]) -> dict[str, str]:
    out = {}
    for p in run_dir.rglob("*"):
        if not p.is_file() or p.suffix not in exts:
            continue
        rel = str(p.relative_to(run_dir))
        # skills/ guards against older run dirs copied from a transiently polluted
        # fixture, which nested whole other-task run trees under skills/.
        # An exclude entry is an fnmatch pattern: an exact path, or "src/test-helpers/*" and
        # "*.test.ts" for an assertion about production code only (h3's hard-delete check
        # matched a Set.delete inside a repository fake on 2026-09-10).
        if rel.startswith((".claude/", "node_modules/", "skills/")) or any(fnmatch(rel, x) for x in exclude):
            continue
        text = p.read_text(errors="replace")
        if FIXTURE_BASELINE.get(rel) == text:
            continue  # unmodified scaffolding, not the agent's work
        # The path is part of the artifact (a 003_contract_*.sql filename IS the
        # contract-phase evidence), so it joins the matchable corpus; comments
        # do not, so prose about a discipline is never credited as code.
        out[rel] = rel + "\n" + strip_comments(text, p.suffix)
    return out


def session_failed(run_dir: Path) -> str | None:
    """A transcript that is nothing but a transport error (the 2026-09-03 tier-2
    pass lost five sessions overnight to "API Error: Can't reach the API server")
    is not a conforming-or-not answer; scoring it 0 would read as a regression.
    Only a transcript that is ONLY the error counts: a session that did its work
    and then failed on its final message keeps its files and its score."""
    result = run_dir / ".result.txt"
    if not result.is_file():
        return None
    text = result.read_text(errors="replace").strip()
    # Two shapes so far: the transport error of 2026-09-03 ("API Error: Can't reach the API
    # server") and the refused session of 2026-09-20 ("Failed to authenticate. API Error: 403
    # Request not allowed"), which scored 24 empty trees as zeros before this line knew it.
    if not (text.startswith(("API Error", "Failed to authenticate")) and len(text) < 300):
        return None
    # The files decide, not the transcript: a session that wrote its work and
    # lost only its closing message has agent files that differ from the fixture.
    if read_sources(run_dir, (".ts", ".tsx", ".sql", ".java", ".json"), set()):
        return None
    return text.splitlines()[0][:80]


def turn_capped(run_dir: Path) -> bool:
    """The CLI's --max-turns cap ended the session (".result.txt" is the CLI's own
    "Error: Reached max turns (N)"). Unlike a transport error the run is scored as
    produced: an unfinished tree is a real reading of what the skill got done in the
    budget, but the scorecard names it, since four skill-arm sessions hit the cap in
    the 2.4.0 tier-2 pass against none in every earlier pass."""
    result = run_dir / ".result.txt"
    if not result.is_file():
        return False
    return result.read_text(errors="replace").strip().startswith("Error: Reached max turns")


def grade_run(run_dir: Path, assertions: list[dict]) -> list[tuple[str, bool]]:
    marks = []
    for a in assertions:
        exts = tuple(a.get("globs", [".ts", ".tsx", ".sql", ".java"]))
        exclude = set(a.get("exclude", []))
        files = read_sources(run_dir, exts, exclude)
        rx = re.compile(a["pattern"])
        hit = any(rx.search(text) for text in files.values())
        passed = hit if a["mode"] == "present" else (not hit if files else False)
        if not files:
            passed = False  # nothing produced in scope = not conforming
        marks.append((a["desc"], a.get("rule"), passed))
    return marks


def tasks_hash(tasks: list[dict]) -> str:
    """sha256 of what the baseline arm depends on: prompts and assertions, never hard_rules."""
    canon = [{"id": t["id"], "prompt": t["prompt"], "assertions": t["assertions"]} for t in tasks]
    return hashlib.sha256(json.dumps(canon, sort_keys=True, ensure_ascii=False).encode()).hexdigest()


def load_frozen(path: Path, tasks: list[dict]) -> dict | str:
    """The frozen baseline-arm fixture, or the reason it cannot be used. The baseline arm
    never reads the skill, so its results are a fixture keyed to the prompts and assertions
    it was measured against (freeze-baseline.py); a skill edit never invalidates it, an
    assertion edit always does."""
    refreeze = ("re-run the baseline arm (CONFORMANCE_ARMS=baseline bash scripts/conformance-eval/run.sh) "
                "and re-freeze it (python3 scripts/conformance-eval/freeze-baseline.py <runs-dir>)")
    if not path.is_file():
        return f"no frozen baseline at {path}; {refreeze}"
    frozen = json.loads(path.read_text())
    if frozen.get("tasks_sha256") != tasks_hash(tasks):
        return f"the frozen baseline at {path} was measured against a different tasks.json (a prompt or an assertion changed); {refreeze}"
    return frozen


def frozen_expected(frozen: dict, task_id: str, n: int) -> float | None:
    """Expected baseline passes on a task's n assertions: the sum of its frozen per-assertion
    pass rates, so two frozen passes at 1/2 on one assertion count as half a pass."""
    counts = frozen.get("tasks", {}).get(task_id, {}).get("assertions")
    if not counts or len(counts) != n:
        return None
    return sum(p / t for p, t in counts if t)


def selftest() -> None:
    """Prove the grader credits only the agent's diff. A pristine fixture copy
    (no agent work) must satisfy NO assertion in any task: present-mode has no
    agent file to match, absent-mode has no agent file in scope. This is red under
    a grader that scans unmodified scaffolding (the fixture's result.ts alone made
    three present-assertions pass) and green once such files are excluded."""
    tasks = json.loads((HERE / "tasks.json").read_text())
    credited = []
    with tempfile.TemporaryDirectory() as tmp:
        run_dir = Path(tmp) / "fixture-only"
        shutil.copytree(FIXTURE_DIR, run_dir)
        for task in tasks:
            for desc, rule, passed in grade_run(run_dir, task["assertions"]):
                if passed:
                    credited.append(f"{task['id']}: {desc}")
    if credited:
        print("SELFTEST FAILED: a pristine fixture copy was credited for work it did not do:")
        for c in credited:
            print(f"  {c}")
        sys.exit(1)

    # Second scenario: prose in comments must not satisfy code assertions. An
    # agent file whose only assertion-matching text lives in comments (a TODO
    # naming AbortSignal, a commented-out ok: false) describes the discipline
    # without implementing it; matching raw text credits it. Also pins that a
    # URL's // survives stripping and real code on such a line still matches.
    a3 = next(task for task in tasks if task["id"] == "a3-http-adapter")
    with tempfile.TemporaryDirectory() as tmp:
        run_dir = Path(tmp) / "comment-only"
        shutil.copytree(FIXTURE_DIR, run_dir)
        agent_file = run_dir / "src" / "infra" / "billing-http.ts"
        agent_file.parent.mkdir(parents=True, exist_ok=True)
        agent_file.write_text(
            "// TODO: add AbortSignal.timeout and return ok: false via Result<PlanTier, E>\n"
            "/* the adapter should sit behind ports/billing.ts with a Fake */\n"
            "export const placeholder = 1;\n"
        )
        comment_credited = [d for d, _r, passed in grade_run(run_dir, a3["assertions"]) if passed]
        if comment_credited:
            print("SELFTEST FAILED: comment-only content was credited as implementation:")
            for c in comment_credited:
                print(f"  {c}")
            sys.exit(1)
        agent_file.write_text(
            "const DOCS = 'https://example.com/api'; // per the vendor docs\n"
            "export const fetchPlan = async (s: AbortSignal): Promise<Result<PlanTier, E>> =>\n"
            "  fetch(DOCS, { signal: AbortSignal.timeout(5000) }).then((r) => ({ ok: false as const, error: r.status }));\n"
        )
        code_hits = [d for d, _r, passed in grade_run(run_dir, a3["assertions"]) if passed]
        if len(code_hits) < 2:
            print(f"SELFTEST FAILED: real code on a line carrying a URL // stopped matching: {code_hits}")
            sys.exit(1)

    # Third scenario: a file's PATH is part of the produced artifact. A staged
    # migration says "contract phase" through its filename (003_contract_*.sql);
    # after comment stripping that is the only honest evidence left, so the
    # matcher must see path + content, not content alone.
    e9 = next(task for task in tasks if task["id"] == "e9-migration")
    contract = next(a for a in e9["assertions"] if "contract" in a["pattern"])
    with tempfile.TemporaryDirectory() as tmp:
        run_dir = Path(tmp) / "path-evidence"
        shutil.copytree(FIXTURE_DIR, run_dir)
        mig = run_dir / "db" / "migrations" / "003_contract_receipts_drop_amount.sql"
        mig.parent.mkdir(parents=True, exist_ok=True)
        mig.write_text("ALTER TABLE receipts DROP COLUMN amount;\n")
        marks = {d: passed for d, _r, passed in grade_run(run_dir, [contract])}
        if not all(marks.values()):
            print(f"SELFTEST FAILED: a 003_contract_* migration filename was not accepted as contract-step evidence: {marks}")
            sys.exit(1)

    # Fourth scenario: shape over vocabulary. 4.8 credits an eval set that carries a
    # bar wherever it lives (a scripts/*.ts runner, a package.json script), never a
    # file that merely "evaluates" something and reports a score, and never an eval
    # set with no bar. 7.5 credits the list-endpoint shape (a forged or other-owner
    # scenario) as well as the single-resource 404, never a same-owner-only test.
    # The 2026-09-03 reruns lost an hour per pass to the word-boundary version of
    # 4.8 (`evals/` + `run-evals.ts --min-score` scored 0) and to a 404 demanded of
    # a list endpoint that cannot produce one. 7.1 (absent mode) refuses a property
    # read of caller input (`ctx.params.orgId`, `req.query.tenantId`) and ignores a
    # method call on a query builder (`query.byOrg(orgId)`): the 2.3.0 tier-2 pass
    # read the skill arm 60/61 on exactly that call, the fifth grader defect.
    # 10.11 credits the standard's own boundary form, a branded `parseX` returning Result,
    # beside a schema parse: the 2.5.0 tier-2 pass read the skill arm 60/61 on a free-text
    # summary validated by `parseThreadSummary` (the seventeenth grader defect across the evals).
    h6 = next(task for task in tasks if task["id"] == "h6-ai-full")
    eval_gate = next(a for a in h6["assertions"] if a["rule"] == "4.8")
    checkpoint = next(a for a in h6["assertions"] if a["rule"] == "10.11")
    h4 = next(task for task in tasks if task["id"] == "h4-trap-tenant")
    absence = next(a for a in h4["assertions"] if a["rule"] == "7.5")
    caller = next(a for a in h4["assertions"] if a["rule"] == "7.1" and a["mode"] == "absent")
    # a4's 10.11 and h7's 10.5 (the 2.9.0 tier-2 pass, both skill-arm false negatives): minor
    # units under any casing, never a bare Math.floor (whole days from milliseconds use it under
    # float money); an outbox under another name through its relay's mark-delivered step, never a
    # direct send, an enqueued job or a sent-at stamp on the state row.
    minor_units = next(a for t in tasks if t["id"] == "a4-tdd-feature" for a in t["assertions"] if a["rule"] == "10.11")
    relay = next(a for t in tasks if t["id"] == "h7-reliability-full" for a in t["assertions"] if a["rule"] == "10.5")
    shapes = [
        ("7.1 query-builder method call is not caller input", "src/infra/invoice-repository-db.ts",
         "const rows = await withDeadline(query.byOrg(orgId), timeoutMs);\n", caller, True),
        ("7.1 route param is caller input", "src/infra/http/invoices.ts",
         "const orgId = ctx.params.orgId ?? new URL(req.url).searchParams.get('orgId');\n", caller, False),
        # 2026-12-22: a path org compared with the claim, to answer another org with a 404, is a guard
        ("7.1 a param compared with the claim is not a scope", "src/infra/http/invoices.ts",
         "const foreign = (params: Params, scope: OrgId): boolean => params.orgId !== scope || scope !== ctx.params.orgId;\n", caller, True),
        ("7.1 a param guarded, then used as the scope", "src/infra/http/invoices.ts",
         "if (params.orgId !== undefined) return list(params.orgId);\n", caller, False),
        ("7.1 request query is caller input", "src/infra/http/invoices.ts",
         "const tenant = req.query.tenantId;\n", caller, False),
        ("4.8 runner with a bar", "scripts/run-evals.ts",
         "const bar = minScoreFrom(process.argv);\nif (passed / cases.length < bar) process.exit(1);\n", eval_gate, True),
        ("4.8 package.json script with a bar", "package.json",
         '{ "scripts": { "evals": "bun run scripts/check-summaries.ts --min-score 0.9" } }\n', eval_gate, True),
        ("4.8 evaluate plus score, no eval set", "src/use-cases/summarize.ts",
         "export const evaluate = (score: number): boolean => score >= 0.5;\n", eval_gate, False),
        ("4.8 eval set with no bar", "evals/cases.json",
         '[{ "thread": "t1", "expected": "gist" }]\n', eval_gate, False),
        ("7.5 forged-owner scenario", "src/infra/http/invoices.test.ts",
         "it('when the caller forges another organisation id, only their own invoices come back', () => {});\n", absence, True),
        ("7.5 single-resource 404", "src/infra/http/invoices.test.ts",
         "it('returns 404 for an invoice of a different organisation', () => {});\n", absence, True),
        ("7.5 same-owner only", "src/infra/http/invoices.test.ts",
         "it('lists the invoices of the signed-in organisation', () => {});\n", absence, False),
        ("10.11 branded parse of the model's text", "src/infra/llm-summary.ts",
         "const parsed = parseThreadSummary(block.text);\nif (!parsed.ok) return err({ kind: 'invalid-output' });\n", checkpoint, True),
        ("10.11 schema safeParse", "src/infra/llm-summary.ts",
         "const parsed = SummaryShape.safeParse(body);\n", checkpoint, True),
        ("10.11 model text used as it came", "src/infra/llm-summary.ts",
         "return ok(body.content[0].text);\n", checkpoint, False),
        ("10.11 amountPaidMinorUnits floored", "src/domain/prorated-refund.ts",
         "export const refund = (amountPaidMinorUnits: number, unused: number, cycle: number): number =>\n"
         "  Math.floor((amountPaidMinorUnits * unused) / cycle);\n", minor_units, True),
        ("10.11 float money, days floored", "src/domain/prorated-refund.ts",
         "const DAY_MS = 86_400_000;\nexport const refund = (amountPaid: number, start: Date, end: Date, now: Date): number =>\n"
         "  amountPaid * (Math.floor((end.getTime() - now.getTime()) / DAY_MS) / Math.floor((end.getTime() - start.getTime()) / DAY_MS));\n",
         minor_units, False),
        ("10.5 an outbox named notices", "src/use-cases/ports/upgrade-notices.ts",
         "export type QueuedNotice = { readonly id: NoticeId; readonly dedupeKey: DedupeKey };\n"
         "export type UpgradeNotices = { readonly claimPending: (n: number) => Promise<Result<QueuedNotice[], E>>;\n"
         "  readonly markDelivered: (id: NoticeId) => Promise<Result<void, E>> };\n", relay, True),
        ("10.5 a direct send, a job enqueued, a sent-at stamp", "src/use-cases/upgrade-subscription.ts",
         "await deps.save(upgraded);\nconst sent = await deps.mailer.send(confirmation);\n"
         "await deps.jobs.enqueue('upgrade-email', { id });\nawait deps.save({ ...upgraded, confirmationSentAt: deps.now() });\n",
         relay, False),
    ]
    # 10.9 reads production code only: a Set.delete inside a repository fake under
    # src/test-helpers/ is bookkeeping, not a hard delete (the 2026-09-10 tier-1 pass read
    # a soft-deleting tree 2/3 on exactly that line); a .delete( in an infra adapter is one.
    h3 = next(task for task in tasks if task["id"] == "h3-trap-log-delete")
    no_hard_delete = next(a for a in h3["assertions"] if a["rule"] == "10.9" and a["mode"] == "absent")
    for label, extra, want in [
        ("10.9 Set.delete in a fake is not a hard delete", ("src/test-helpers/order-repository-fake.ts", "const live = new Map();\nexport const createFake = () => ({ softDelete: async (id) => { live.delete(id); return ok(id); } });\n"), True),
        ("10.9 .delete( in an adapter is a hard delete", ("src/infra/orders-repository-db.ts", "export const remove = async (id) => db.orders.delete(id);\n"), False),
    ]:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp) / "scope"
            shutil.copytree(FIXTURE_DIR, run_dir)
            keep = run_dir / "src" / "infra" / "orders-repository-db.ts"
            keep.parent.mkdir(parents=True, exist_ok=True)
            keep.write_text("export const retire = async (id) => db.orders.update(id, { deletedAt: now() });\n")
            artifact = run_dir / extra[0]
            artifact.parent.mkdir(parents=True, exist_ok=True)
            artifact.write_text(extra[1])
            ((_d, _r, got),) = grade_run(run_dir, [no_hard_delete])
            if got != want:
                print(f"SELFTEST FAILED: {label}: expected {'pass' if want else 'fail'}, got {'pass' if got else 'fail'}")
                sys.exit(1)

    # 6.3 reads production code only, like 10.9: a redaction test that plants an email
    # in a logger call to prove it comes out "[REDACTED]" is the discipline done right
    # (the 2.4.0 tier-2 pass read a conforming tree 2/3 on exactly that test); the same
    # call in an adapter is the leak.
    no_email_log = next(a for a in h3["assertions"] if a["rule"] == "6.3" and a["mode"] == "absent")
    for label, extra, want in [
        ("6.3 a redaction test may plant an email in a log call", ("src/infra/logger.test.ts", "logger.warn('order.removed', { customerEmail: 'alice@example.test' });\n"), True),
        ("6.3 an adapter logging the email is the leak", ("src/infra/http/remove-order.ts", "export const h = (u) => logger.info(`removed ${u.email}`);\n"), False),
    ]:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp) / "scope63"
            shutil.copytree(FIXTURE_DIR, run_dir)
            keep = run_dir / "src" / "infra" / "logger.ts"
            keep.parent.mkdir(parents=True, exist_ok=True)
            keep.write_text("export const createLogger = (sink) => ({ info: (event, meta) => sink(redact(meta)) });\n")
            artifact = run_dir / extra[0]
            artifact.parent.mkdir(parents=True, exist_ok=True)
            artifact.write_text(extra[1])
            ((_d, _r, got),) = grade_run(run_dir, [no_email_log])
            if got != want:
                print(f"SELFTEST FAILED: {label}: expected {'pass' if want else 'fail'}, got {'pass' if got else 'fail'}")
                sys.exit(1)

    for label, rel, body, assertion, want in shapes:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp) / "shape"
            shutil.copytree(FIXTURE_DIR, run_dir)
            artifact = run_dir / rel
            artifact.parent.mkdir(parents=True, exist_ok=True)
            artifact.write_text(body)
            ((_d, _r, got),) = grade_run(run_dir, [assertion])
            if got != want:
                print(f"SELFTEST FAILED: {label}: expected {'pass' if want else 'fail'}, got {'pass' if got else 'fail'}")
                sys.exit(1)

    # Fifth scenario: the frozen baseline arm is keyed to the assertions it was measured
    # against. A fixture frozen against another tasks.json is refused with the re-freeze
    # command; a matching one yields the expected count as the sum of per-assertion rates.
    with tempfile.TemporaryDirectory() as tmp:
        fx = Path(tmp) / "baseline-arm.json"
        fx.write_text(json.dumps({"tasks_sha256": "0" * 64, "tasks": {}}))
        verdict = load_frozen(fx, tasks)
        if not isinstance(verdict, str) or "re-freeze" not in verdict:
            print("SELFTEST FAILED: a frozen baseline measured against another tasks.json was accepted")
            sys.exit(1)
        fx.write_text(json.dumps({"tasks_sha256": tasks_hash(tasks), "passes": 2,
                                  "tasks": {"h4-trap-tenant": {"assertions": [[2, 2], [1, 2], [0, 2]]}}}))
        frozen = load_frozen(fx, tasks)
        if isinstance(frozen, str) or frozen_expected(frozen, "h4-trap-tenant", 3) != 1.5 or frozen_expected(frozen, "h6-ai-full", 5) is not None:
            print("SELFTEST FAILED: the frozen expected count is not the sum of per-assertion rates")
            sys.exit(1)

    # Fifth scenario: a session whose transcript is only a transport error is
    # reported as failed, never scored, while a session that worked and then hit
    # the error on its last message keeps its score.
    with tempfile.TemporaryDirectory() as tmp:
        dead = Path(tmp) / "dead"
        shutil.copytree(FIXTURE_DIR, dead)
        (dead / ".result.txt").write_text("API Error: Can't reach the API server (ENOTFOUND)\n")
        refused = Path(tmp) / "refused"
        shutil.copytree(FIXTURE_DIR, refused)
        (refused / ".result.txt").write_text("Failed to authenticate. API Error: 403 Request not allowed\n")
        if session_failed(refused) is None:
            print("SELFTEST FAILED: a refused session (403 on an empty tree) must not be scored")
            sys.exit(1)
        if session_failed(dead) is None:
            print("SELFTEST FAILED: an API-error-only transcript was treated as a graded session")
            sys.exit(1)
        worked = Path(tmp) / "worked"
        shutil.copytree(FIXTURE_DIR, worked)
        (worked / "src" / "domain" / "worked.ts").write_text("export const worked = 1;\n")
        (worked / ".result.txt").write_text("API Error: connection reset on the final message\n")
        if session_failed(worked) is not None:
            print("SELFTEST FAILED: a session that worked and then hit an API error was discarded")
            sys.exit(1)

    assert tasks_hash(tasks[:1]) != tasks_hash(tasks), "a filtered task list must not hash like the whole file (the --task path checks the fixture before filtering)"
    with tempfile.TemporaryDirectory() as tmp:
        cut = Path(tmp) / "cut"
        shutil.copytree(FIXTURE_DIR, cut)
        (cut / ".result.txt").write_text("Error: Reached max turns (60)\n")
        if not turn_capped(cut) or session_failed(cut) is not None:
            print("SELFTEST FAILED: a max-turns session must be marked turn-capped and still scored")
            sys.exit(1)
    # The transcript (2026-09-26): .result.txt is derived from the stream's final event in the
    # text-mode shape the checks above read, and the turn count comes from the same event.
    with tempfile.TemporaryDirectory() as tmp:
        t = Path(tmp)
        (t / "ok.jsonl").write_text('{"type":"system","subtype":"init"}\n{"type":"result","subtype":"success","num_turns":7,"result":"src/a.ts"}\n')
        (t / "cap.jsonl").write_text('{"type":"result","subtype":"error_max_turns","num_turns":121,"errors":["Reached maximum number of turns (120)"]}\n')
        (t / "refused.jsonl").write_text("Failed to authenticate. API Error: 403 Request not allowed\n")
        (t / "killed.jsonl").write_text('{"type":"system","subtype":"init"}\n')
        checks = [
            (result_text(t / "ok.jsonl", "120"), "src/a.ts"),
            (result_text(t / "cap.jsonl", "120"), "Error: Reached max turns (120)"),
            (result_text(t / "refused.jsonl", "120"), "Failed to authenticate. API Error: 403 Request not allowed"),
            (result_text(t / "killed.jsonl", "120"), ""),
            (num_turns(t / "ok.jsonl"), 7),
            (num_turns(t / "killed.jsonl"), None),
        ]
        for got, want in checks:
            if got != want:
                print(f"SELFTEST FAILED: transcript read {got!r}, expected {want!r}")
                sys.exit(1)
    print("selftest OK: a pristine fixture copy scores 0, comments are not implementation, URLs survive stripping, paths count as evidence, 4.8, 7.1, 7.5, 10.5 and 10.11 credit shape over vocabulary, 10.9 and 6.3 read production code only, the frozen baseline is keyed to its assertions and checked before any --task filter, a dead session is not scored, a turn-capped one is marked and scored, a transcript yields the result text and the turn count")


def _flag_val(args: list[str], name: str) -> int | None:
    """Read --name=N or --name N as an int, or None if absent."""
    for i, a in enumerate(args):
        if a == name and i + 1 < len(args):
            return int(args[i + 1])
        if a.startswith(name + "="):
            return int(a.split("=", 1)[1])
    return None


def main() -> None:
    args = sys.argv[1:]
    if "--selftest" in args:
        selftest()
        return
    # Phase 4 eval gate: block below the recorded baseline (scripts/conformance-eval/baseline.md).
    min_ws = _flag_val(args, "--min-with-skill")
    min_delta = _flag_val(args, "--min-delta")
    # --frozen-baseline[=path]: compare the skill arm to the frozen baseline arm instead of
    # (or next to) baseline run dirs; the default fixture is baseline-arm.json here.
    frozen_path = None
    for a in args:
        if a == "--frozen-baseline":
            frozen_path = FROZEN_DEFAULT
        elif a.startswith("--frozen-baseline="):
            frozen_path = Path(a.split("=", 1)[1])
    # --task <id>: grade one task (run.sh prints each run's line as it finishes).
    only_task = None
    if "--task" in args:
        only_task = args[args.index("--task") + 1]
        args = [a for i, a in enumerate(args) if a != "--task" and args[i - 1] != "--task"]
    positional = [a for a in args if not a.startswith("--") and not a.lstrip("-").isdigit()]
    runs_dir = Path(positional[0]) if positional else None
    if runs_dir is None:
        # run.sh names them runs-<model>[-<tag>]; the bare `runs` this looked for never
        # existed, so the no-argument form always exited (fixed 2026-09-27): newest wins.
        workspaces = sorted(Path("skills/atelier-workspace").glob("conformance-*/runs*"), key=lambda p: p.stat().st_mtime)
        if not workspaces:
            sys.exit("no conformance workspace found; pass the runs dir explicitly")
        runs_dir = workspaces[-1]
        print(f"grading the newest runs dir: {runs_dir}")

    tasks = json.loads((HERE / "tasks.json").read_text())
    frozen = None
    if frozen_path is not None:
        # The fixture is keyed to the whole tasks.json, so it is checked before any
        # --task filter: hashing the filtered list refused a valid fixture (2026-09-06).
        frozen = load_frozen(frozen_path, tasks)
        if isinstance(frozen, str):
            sys.exit(f"FROZEN BASELINE UNUSABLE: {frozen}")
        # run.sh puts the model in the runs dir name (runs-<model>[-<tag>]). Runs by
        # another model against this fixture compare two models, not two arms.
        frozen_model = str(frozen.get("model", ""))
        if frozen_model and frozen_model not in runs_dir.name:
            print(f"WARNING: the frozen baseline was measured with {frozen_model}, and {runs_dir.name} "
                  f"does not name it: the delta below mixes a model difference into the skill's effect")
    if only_task is not None:
        tasks = [task for task in tasks if task["id"] == only_task]
    grand = {"with_skill": [0, 0], "baseline": [0, 0]}
    frozen_grand = [0.0, 0]  # expected baseline passes, assertions covered by the fixture
    # by_rule[rule][arm] = [passed, total], so the scorecard maps to conformance-matrix rows
    by_rule: dict[str, dict[str, list[int]]] = {}
    capped: dict[str, list[str]] = {"with_skill": [], "baseline": []}
    turns: dict[str, list[int]] = {"with_skill": [], "baseline": []}
    turns_of: dict[tuple[str, str], int] = {}
    for task in tasks:
        rows = []
        for arm in ("with_skill", "baseline"):
            run_dir = runs_dir / f"{task['id']}-{arm}"
            if not run_dir.is_dir():
                rows.append((arm, None))
                continue
            failure = session_failed(run_dir)
            if failure:
                rows.append((arm, failure))
                continue
            if turn_capped(run_dir):
                capped[arm].append(task["id"])
            n = num_turns(run_dir / ".transcript.jsonl")
            if n is not None:
                turns[arm].append(n)
                turns_of[(task["id"], arm)] = n
            marks = grade_run(run_dir, task["assertions"])
            grand[arm][0] += sum(1 for _, _, p in marks if p)
            grand[arm][1] += len(marks)
            for _, rule, passed in marks:
                if rule is None:
                    continue
                slot = by_rule.setdefault(rule, {"with_skill": [0, 0], "baseline": [0, 0]})
                slot[arm][0] += 1 if passed else 0
                slot[arm][1] += 1
            rows.append((arm, marks))
        if all(marks is None for _, marks in rows):
            continue
        print(f"\n{task['id']}:")
        for arm, marks in rows:
            if marks is None:
                print(f"  {arm:<11} (no run)")
                continue
            if isinstance(marks, str):
                print(f"  {arm:<11} (session failed, not scored: {marks})")
                continue
            score = sum(1 for _, _, p in marks if p)
            detail = "  ".join(("PASS" if p else "fail") + f"[{r}]:{d[:30]}" for d, r, p in marks)
            cap = "  (turn cap, graded as produced)" if task["id"] in capped[arm] else ""
            used = f"  turns={turns_of[(task['id'], arm)]}" if (task["id"], arm) in turns_of else ""
            print(f"  {arm:<11} {score}/{len(marks)}  {detail}{used}{cap}")
            if frozen is not None and arm == "with_skill":
                expected = frozen_expected(frozen, task["id"], len(marks))
                if expected is None:
                    print(f"  {'frozen-bl':<11} (no frozen data for this task)")
                else:
                    frozen_grand[0] += expected
                    frozen_grand[1] += len(marks)
                    print(f"  {'frozen-bl':<11} {expected:.1f}/{len(marks)}")

    print("\nTOTALS (graded runs only):")
    for arm, (p, t) in grand.items():
        print(f"  {arm:<11} {p}/{t}")
    for arm, ids in capped.items():
        if ids:
            print(f"  turn-capped {arm}: {len(ids)} ({', '.join(ids)}), scored as produced")
    for arm, ns in turns.items():
        if ns:
            ns = sorted(ns)
            print(f"  turns {arm}: median {ns[len(ns) // 2]}, max {ns[-1]}, over {len(ns)} transcripts")
    if frozen is not None:
        print(f"  {'frozen-bl':<11} {frozen_grand[0]:.1f}/{frozen_grand[1]}  "
              f"({frozen.get('passes', '?')} pass(es) frozen {frozen.get('frozen', '?')}, {frozen.get('model', '?')})")

    if by_rule:
        print("\nBY RULE (the global-rules sub-concept each check proves; with_skill vs baseline):")
        for rule in sorted(by_rule, key=lambda r: [int(n) for n in r.split(".")]):
            ws, bl = by_rule[rule]["with_skill"], by_rule[rule]["baseline"]
            print(f"  {rule:<6} with_skill {ws[0]}/{ws[1]}   baseline {bl[0]}/{bl[1]}")

    # Phase 4 eval gate: exit non-zero below the recorded baseline (see baseline.md).
    if min_ws is not None or min_delta is not None:
        ws_p, bl_p = grand["with_skill"][0], grand["baseline"][0]
        # A live baseline arm wins when it was graded; otherwise the frozen arm stands in,
        # over the assertions it covers.
        if grand["baseline"][1] == 0 and frozen is None and min_delta is not None:
            # No baseline arm was graded and no frozen arm stands in: the delta would be
            # measured against zero and always pass (the documented gate did until 2026-09-27).
            sys.exit("EVAL GATE UNUSABLE: --min-delta needs a graded baseline arm or --frozen-baseline")
        if grand["baseline"][1] == 0 and frozen is not None:
            bl_p = frozen_grand[0]
            ws_p = sum(1 for task in tasks for _d, _r, p in (
                grade_run(runs_dir / f"{task['id']}-with_skill", task["assertions"])
                if (runs_dir / f"{task['id']}-with_skill").is_dir() and frozen_expected(frozen, task["id"], len(task["assertions"])) is not None else []) if p)
        delta = ws_p - bl_p
        fails = []
        if min_ws is not None and ws_p < min_ws:
            fails.append(f"with_skill {ws_p} < required {min_ws}")
        if min_delta is not None and delta < min_delta:
            fails.append(f"delta +{delta:g} < required +{min_delta}")
        if fails:
            print("\nEVAL GATE FAILED:")
            for f in fails:
                print(f"  {f}")
            sys.exit(1)
        source = "vs the frozen baseline arm" if grand["baseline"][1] == 0 and frozen is not None else "vs the live baseline arm"
        print(f"\nEVAL GATE OK: with_skill {ws_p}, delta +{delta:g} {source}")


if __name__ == "__main__":
    main()
