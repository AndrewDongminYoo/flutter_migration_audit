"""Record what `fma.rules.audit` returns, for the Dart port.

It runs in the same pytest run as `signals_recorder` (FMA_RECORD_SIGNALS=1),
on the same RECORDED_FILES. While they run, `fma.rules.audit` is wrapped.
Each top-level call is recorded per test with its versions, the `AppInputs`
state it read, and, per finding, the key, the verdict, the cited spec keys,
the missing evidence and the clue locations. The report text is Korean and
the Dart port writes English, so no text is recorded; the notes are recorded
as a count. At the end, both samples are audited for each supported range.

The recorder writes OUTPUT, which the Dart test
`test/edge_to_edge/rules_parity_test.dart` replays. It fails instead when a
test failed or was skipped, when the run does not select every test that
signals_recorder collects, when a sample audit is missing, when a file of
AUDIT_FILES records no audit, when a test calls `audit` in a way that cannot
be replayed and is not in EXCLUDED, and when a test in EXCLUDED did not run or
made no such call.
"""

from __future__ import annotations

import functools
import inspect
import json
import tempfile
from pathlib import Path

import pytest
import signals_recorder
from signals_recorder import REPO, SAMPLES, posix, state, strip_prefix

OUTPUT = REPO / "test/data/edge_to_edge_rules_parity.json"
RANGES = (("3.24.5", "3.27.1"), ("3.32.5", "3.35.1"))

# The files of signals_recorder.RECORDED_FILES with a replayable `audit` call.
AUDIT_FILES = (
    "tests/test_android16.py",
    "tests/test_inherited_opt_out.py",
    "tests/test_manifest.py",
    "tests/test_mode_wording.py",
    "tests/test_rules.py",
    "tests/test_source_sets.py",
)

# Tests whose `audit` calls cannot be replayed, with the reason. A key is the
# test function, without parameters.
EXCLUDED = {
    "tests/test_rules.py::test_missing_evidence_downgrades_verdict": "replaces a spec of rules.E with one that no doc holds",
    "tests/test_signals.py::test_report_text_follows_the_target_release": "adds a Flutter release that fma.versions does not have",
}


class NotReplayable(Exception):
    pass


class Recorder:
    def __init__(self):
        self.depth = 0
        self.item = None
        self.test = None
        self.audits: dict[str, dict[str, dict]] = {}
        self.not_replayable: dict[str, list[str]] = {}
        self.passed: set[str] = set()
        self.errors: list[str] = []
        self.specs = None  # rules.E and rules.A16 as installed
        self.releases = None  # versions.RELEASES and SUPPORTED_RANGES as installed


R = Recorder()


def _record(current, target, inputs, index, report) -> dict:
    from fma import rules, versions
    from fma.corpus import Index
    from fma.dense import Dense

    if (dict(rules.E), dict(rules.A16)) != R.specs:
        raise NotReplayable("the specs of fma.rules are patched")
    if (dict(versions.RELEASES), list(versions.SUPPORTED_RANGES)) != R.releases:
        raise NotReplayable("the releases of fma.versions are patched")
    if not isinstance(index, (Index, Dense)):
        raise NotReplayable(f"the retriever is a {type(index).__name__}")
    _, tgt = versions.check_range(current, target)
    max_configs = rules.auditor_class(tgt).MAX_CONFIGS
    if max_configs != rules.Auditor.MAX_CONFIGS:
        raise NotReplayable("the auditor classes have different MAX_CONFIGS")
    args = getattr(R.item, "funcargs", None) or {}
    tmp = args.get("tmp_path")
    prefix = f"{tmp.as_posix()}/" if tmp is not None else None

    def norm(value):
        return strip_prefix(value, prefix) if prefix else value

    findings = [
        {
            "clues": [[posix(c.file), c.line] for c in f.clues],
            "evidence": [
                {"later_correction": e.later_correction, "spec_key": e.spec_key}
                for e in f.evidence
            ],
            "key": f.key,
            "missing_evidence": list(f.missing_evidence),
            "verdict": f.verdict,
        }
        for f in report.findings
    ]
    record = {
        "current": current,
        "findings": norm(findings),
        "inputs": norm(state(inputs)),
        "max_configs": max_configs,
        "notes": len(report.notes),
        "target": target,
    }
    files = record["inputs"]["files"] + [c[0] for f in findings for c in f["clues"]]
    if any(Path(norm(f)).is_absolute() for f in files):
        raise NotReplayable("an input path is outside the test's tmp_path")
    return record


def _audit(orig):
    @functools.wraps(orig)
    def wrapper(*args, **kwargs):
        if R.depth or R.test is None:
            return orig(*args, **kwargs)
        a = inspect.signature(orig).bind(*args, **kwargs).arguments
        R.depth += 1
        try:
            report = orig(*args, **kwargs)
        finally:
            R.depth -= 1
        try:
            record = _record(a["current"], a["target"], a["inputs"], a["index"], report)
        except NotReplayable as e:
            R.not_replayable.setdefault(R.test, []).append(str(e))
            return report
        key = json.dumps(record, sort_keys=True, ensure_ascii=False)
        R.audits.setdefault(R.test, {}).setdefault(key, record)
        return report

    return wrapper


def install():
    """Wrap `fma.rules.audit`. Call this after `signals_recorder.install()`
    and before any other module imports names from `fma.rules`."""
    from fma import rules, versions

    R.specs = (dict(rules.E), dict(rules.A16))
    R.releases = (dict(versions.RELEASES), list(versions.SUPPORTED_RANGES))
    rules.audit = _audit(rules.audit)


# --- pytest hooks -----------------------------------------------------------


class Plugin:
    @pytest.hookimpl(hookwrapper=True)
    def pytest_runtest_protocol(self, item, nextitem):
        R.item, R.test = item, item.nodeid
        yield
        R.item, R.test = None, None

    def pytest_runtest_logreport(self, report):
        if report.failed or report.skipped:
            R.errors.append(f"{report.nodeid}: {report.when} {report.outcome}")
        elif report.when == "call":
            R.passed.add(report.nodeid)

    # The signals recorder adds most of its errors in its own sessionfinish.
    # Run after it, so a run that it rejects does not write this file.
    @pytest.hookimpl(trylast=True)
    def pytest_sessionfinish(self, session, exitstatus):
        from fma import rules, signals
        from fma.corpus import default_index

        # A failed run holds only part of the audits. Keep the old recording.
        if exitstatus != pytest.ExitCode.OK or R.errors:
            R.errors.append(f"pytest exited with {exitstatus!r}; not recorded")
            return
        # A partial run (-k, -m, --deselect, --lf) exits OK but drops the
        # audits of the tests that did not run, and the signals recorder then
        # keeps its old recording. signals_recorder.R holds the selection.
        S = signals_recorder.R
        if S.errors or S.collected - S.passed:
            R.errors.append("the signals recorder does not record this run; not recorded")
            session.exitstatus = pytest.ExitCode.TESTS_FAILED
            return
        for sample in SAMPLES:
            R.test = sample
            for current, target in RANGES:
                rules.audit(current, target, signals.discover(REPO / sample), default_index())
            R.test = None
            if len(R.audits.get(sample, {})) != len(RANGES):
                R.errors.append(f"{sample}: does not record one audit per range")
        for path in AUDIT_FILES:
            if not any(nodeid.startswith(f"{path}::") for nodeid in R.audits):
                R.errors.append(f"{path}: records no audit")
        for nodeid, reasons in sorted(R.not_replayable.items()):
            if nodeid.split("[")[0] not in EXCLUDED:
                R.errors.append(f"{nodeid}: cannot be replayed ({reasons[0]}) and is not in EXCLUDED")
        ran = {nodeid.split("[")[0] for nodeid in R.passed}
        blocked = {nodeid.split("[")[0] for nodeid in R.not_replayable}
        for test in sorted(EXCLUDED):
            if test not in ran:
                R.errors.append(f"{test}: is in EXCLUDED but did not run")
            elif test not in blocked:
                R.errors.append(f"{test}: is in EXCLUDED but every audit it calls replays")
        if R.errors:
            session.exitstatus = pytest.ExitCode.TESTS_FAILED
            return
        tests = {
            nodeid: {"audits": list(audits.values())}
            for nodeid, audits in sorted(R.audits.items())
        }
        text = json.dumps(
            {"excluded": EXCLUDED, "tests": tests},
            ensure_ascii=False,
            indent=1,
            sort_keys=True,
        )
        local = ("pytest-of-", f"{tempfile.gettempdir()}/", f"{REPO}/")
        if any(p in text for p in local):
            R.errors.append("the recording holds an absolute local path")
            session.exitstatus = pytest.ExitCode.TESTS_FAILED
            return
        OUTPUT.write_text(text + "\n", encoding="utf-8")

    def pytest_terminal_summary(self, terminalreporter):
        if R.errors:
            terminalreporter.section("rules recorder")
            for e in R.errors:
                terminalreporter.line(e)
        else:
            terminalreporter.line(f"rules recorder: wrote {OUTPUT.relative_to(REPO)}")
