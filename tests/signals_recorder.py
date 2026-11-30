"""Record what the signal readers read and return, for the Dart port.

With FMA_RECORD_SIGNALS=1, pytest runs only RECORDED_FILES. While they run,
the functions of `fma.signals` are wrapped. Each top-level call is recorded
with its inputs and its result, per test, in structured form:

- A case is one `AppInputs`: the reader calls on it in order, the state
  after each call, and the opt-out resolutions on its styles. A case starts
  at the first reader call on an empty `AppInputs`, or at `read_paths` or
  `discover`, which get the directory tree they read. A case stops when the
  test changes the object outside the readers.
- A call is a pure function (such as `best_match`) or `resolve_opt_out` on
  styles that no case holds, with its arguments and result.

At the end, the recorder writes OUTPUT, which the Dart test
`test/edge_to_edge/signals_parity_test.dart` replays. It fails instead when a
test failed or was skipped, when the run left out a test of RECORDED_FILES
(for example with -k), when a test outside EXCLUDED records nothing,
when a test in EXCLUDED records something, or when `best_match` depends on
the order of a set.
"""

from __future__ import annotations

import functools
import inspect
import json
import os
import tempfile
from pathlib import Path

import pytest

ENV = "FMA_RECORD_SIGNALS"
REPO = Path(__file__).resolve().parents[1]
OUTPUT = REPO / "test/data/edge_to_edge_signals_parity.json"
SAMPLES = ("samples/player_default", "samples/player_opt_out")

# The pytest files whose results depend on the readers.
RECORDED_FILES = (
    "tests/test_android16.py",
    "tests/test_inherited_opt_out.py",
    "tests/test_manifest.py",
    "tests/test_mode_wording.py",
    "tests/test_qualifier_locale.py",
    "tests/test_rules.py",
    "tests/test_signals.py",
    "tests/test_source_sets.py",
)

# Tests in RECORDED_FILES that record nothing replayable, with the reason.
# A key is the test function, without parameters.
NO_SIGNALS = "does not call fma.signals"
MODE_ONLY = "checks the wording of mode_test, which reads no input"
EXCLUDED = {
    "tests/test_android16.py::test_quote_is_the_bullet_item_that_holds_the_sentence": NO_SIGNALS,
    "tests/test_android16.py::test_range_is_supported": NO_SIGNALS,
    "tests/test_mode_wording.py::test_hiding_modes_ask_whether_bars_hide_and_how_far_content_draws": MODE_ONLY,
    "tests/test_mode_wording.py::test_manual_asks_whether_the_requested_bars_show": MODE_ONLY,
    "tests/test_rules.py::test_cli_rejects_unsupported_range": "the CLI stops at the version check, before it reads the input",
    "tests/test_rules.py::test_cli_requires_exactly_one_input_form": "the CLI stops at the argument check, before it reads the input",
    "tests/test_rules.py::test_samples_differ_only_in_opt_out_setting": "compares the sample files as text",
    "tests/test_signals.py::test_cli_scope_covers_every_target_release": NO_SIGNALS,
    "tests/test_signals.py::test_evidence_label_names_any_release_snapshot": NO_SIGNALS,
    "tests/test_signals.py::test_every_supported_range_is_accepted": NO_SIGNALS,
    "tests/test_signals.py::test_version_range": NO_SIGNALS,
}

READERS = ("read_dart", "read_gradle", "read_manifest", "read_styles")
PURE = (
    "best_match",
    "canonical_locale",
    "config_name",
    "device_config",
    "locale_parts",
    "normalize_config",
    "qualifier_parts",
    "source_set",
    "unchecked_qualifiers",
)
# The Dart port gives this reason in English; the rest of the text is the same.
UNKNOWN_QUALIFIER = ("알 수 없는 한정자 ", "unknown qualifier ")


class NotReplayable(Exception):
    pass


# --- Serialization ----------------------------------------------------------
# Dicts whose order matters (a device configuration) are lists of pairs, so
# that the output can sort its keys.


def posix(name: str) -> str:
    """`name` with `/` between its parts, as the Dart replay writes it."""
    return name if os.sep == "/" else name.replace(os.sep, "/")


def big_int(n):
    """`n` as the Dart replay writes it: a number that fits in 64 bits, or
    else its decimal digits as a string."""
    return n if n is None or -(2**63) <= n < 2**63 else str(n)


def clue(c):
    return None if c is None else {"file": posix(c.file), "line": c.line, "text": c.text}


def named(t):
    return None if t is None else [t[0], clue(t[1])]


def style(s):
    return {
        "clue": clue(s.clue),
        "name": s.name,
        "opt_out": clue(s.opt_out),
        "opt_out_raw": s.opt_out_raw,
        "opt_out_value": s.opt_out_value,
        "parent": s.parent,
        "qualifier": s.qualifier,
    }


def state(i):
    sdk = i.target_sdk
    return {
        "ambiguous_themes": [named(t) for t in i.ambiguous_themes],
        "app_bars": [clue(c) for c in i.app_bars],
        "dart_provided": i.dart_provided,
        "files": [posix(f) for f in i.files],
        "framework_theme": named(i.framework_theme),
        "gradle_provided": i.gradle_provided,
        "launch_theme": named(i.launch_theme),
        "manifest_provided": i.manifest_provided,
        "merge_directives": [clue(c) for c in i.merge_directives],
        "normal_framework": named(i.normal_framework),
        "normal_theme": named(i.normal_theme),
        "other_themes": [named(t) for t in i.other_themes],
        "overlay_colors": [clue(c) for c in i.overlay_colors],
        "safe_areas": [clue(c) for c in i.safe_areas],
        "scaffolds": [clue(c) for c in i.scaffolds],
        "styles": [style(s) for s in i.styles],
        "styles_provided": i.styles_provided,
        "target_sdk": (
            None
            if sdk is None
            else {
                "clue": clue(sdk.clue),
                "explicit": big_int(sdk.explicit),
                "raw": sdk.raw,
                "uses_flutter_default": sdk.uses_flutter_default,
            }
        ),
        "theme_manifest": i.theme_manifest,
        "ui_modes": [named(t) for t in i.ui_modes],
        "variant_styles": [style(s) for s in i.variant_styles],
    }


def resolution(r):
    if r is None:
        return None
    return {
        "chain": list(r.chain),
        "clue": clue(r.clue),
        "missing_parent": r.missing_parent,
        "source": r.source,
        "styles": [style(s) for s in r.styles],
        "unresolved_value": r.unresolved_value,
        "value": r.value,
    }


def pairs(config):
    return [[k, v] for k, v in config.items()]


def reasons(out):
    def english(reason):
        ko, en = UNKNOWN_QUALIFIER
        return en + reason[len(ko) :] if reason.startswith(ko) else reason

    return [[q, sorted(english(r) for r in rs)] for q, rs in sorted(out.items())]


def strip_prefix(value, prefix):
    if isinstance(value, str):
        return value[len(prefix) :] if value.startswith(prefix) else value
    if isinstance(value, list):
        return [strip_prefix(v, prefix) for v in value]
    if isinstance(value, dict):
        return {k: strip_prefix(v, prefix) for k, v in value.items()}
    return value


def tree(base: Path, root: Path | None, opened: list[Path]) -> dict:
    """The files that the reader opened, and the directories that hold them,
    relative to `base`.

    Other files below `base` (for example a local `android/local.properties`
    in a sample) do not change the result, so the recording leaves them out.
    Two directories are kept although no file in them is opened:
    `build_type_styles` asks whether a `src/main` is next to the source set of
    a file, and `discover` finds nothing below a `root` that is not a
    directory.
    """
    dirs, files = set(), {}
    for p in opened:
        files[p.relative_to(base).as_posix()] = p.read_bytes().decode("utf-8")
        dirs.update(d for d in p.parents if base in d.parents)
        for k, part in enumerate(p.parts):
            main = Path(*p.parts[: k + 1], "main")
            if part == "src" and base in main.parents and main.is_dir():
                dirs.add(main)
    if root is not None and root.is_dir() and base in root.parents:
        dirs.add(root)
    return {
        "dirs": sorted(d.relative_to(base).as_posix() for d in dirs),
        "files": dict(sorted(files.items())),
    }


def under(path: Path, base: Path) -> bool:
    return path == base or base in path.parents


# --- Recording --------------------------------------------------------------


class Case:
    def __init__(self, obj, first_op):
        self.obj = obj  # keeps the object alive, so its id stays unique
        self.ops = [first_op]
        self.last = first_op["after"]
        self.open = True
        self.resolved: set[str] = set()


class Recorder:
    def __init__(self):
        self.depth = 0
        self.item = None
        self.test = None
        self.tests: dict[str, dict] = {}
        self.cases: dict[int, Case] = {}
        self.collected: set[str] = set()
        self.passed: set[str] = set()
        self.errors: list[str] = []

    def entry(self):
        return self.tests.setdefault(self.test, {"cases": [], "calls": {}})

    def tmp_path(self) -> Path | None:
        args = getattr(self.item, "funcargs", None) or {}
        return args.get("tmp_path")

    def new_case(self, obj, op):
        case = Case(obj, op)
        self.cases[id(obj)] = case
        self.entry()["cases"].append(case)
        return case

    def case_of_styles(self, styles):
        for case in self.cases.values():
            if case.obj.styles is styles:
                return case
        return None

    def call(self, fn, args, result):
        key = json.dumps([fn, args], sort_keys=True, ensure_ascii=False)
        self.entry()["calls"].setdefault(
            key, {"args": args, "fn": fn, "result": result}
        )


R = Recorder()


def _run(orig, *args, **kwargs):
    R.depth += 1
    try:
        return orig(*args, **kwargs)
    finally:
        R.depth -= 1


def _bind(orig, args, kwargs):
    bound = inspect.signature(orig).bind(*args, **kwargs)
    bound.apply_defaults()
    return bound.arguments


def _reader(name, orig, signals):
    @functools.wraps(orig)
    def wrapper(*args, **kwargs):
        if R.depth or R.test is None:
            return _run(orig, *args, **kwargs)
        a = _bind(orig, args, kwargs)
        inputs = a["inputs"]
        case = R.cases.get(id(inputs))
        # A case that discover or read_paths started holds its state with the
        # temporary prefix removed, so compare and record on the same terms.
        prefix = case.ops[0].get("prefix") if case is not None else None

        def norm(value):
            return strip_prefix(value, prefix) if prefix else value

        before = norm(state(inputs))
        if case is None:
            clean = before == state(signals.AppInputs())
        else:
            clean = case.open and before == case.last
        result = _run(orig, *args, **kwargs)
        op = {"op": name, "text": a["text"], "name": norm(a["name"])}
        if name == "read_styles":
            op["qualifier"] = a["qualifier"]
            parsed = signals._parse_styles_xml(a["text"])
            op["parser"] = "regex" if parsed is None else "expat"
        op["after"] = norm(state(inputs))
        if case is None and clean:
            R.new_case(inputs, op)
        elif case is not None and clean:
            case.ops.append(op)
            case.last = op["after"]
            case.resolved.clear()
        elif case is not None:
            case.open = False
        return result

    return wrapper


def _paths(name, orig):
    @functools.wraps(orig)
    def wrapper(*args, **kwargs):
        if R.depth or R.test is None:
            return _run(orig, *args, **kwargs)
        a = _bind(orig, args, kwargs)
        root = a["root"]
        paths = a.get("paths")
        result = _run(orig, *args, **kwargs)
        try:
            op = _paths_op(name, root, paths, result)
        except NotReplayable:
            return result
        R.new_case(result, op)
        return result

    return wrapper


def _paths_op(name, root, paths, result):
    given = [Path(root)] if root is not None else []
    given += [Path(p) for p in paths or []]
    tmp = R.tmp_path()
    if tmp is not None and all(under(p, tmp) for p in given):
        base = tmp
    elif root is not None and all(under(Path(p), Path(root)) for p in paths or []):
        base = Path(root)
    else:
        raise NotReplayable("the paths have no common recorded base")
    prefix = f"{base.as_posix()}/"

    def rel(p):
        return "" if Path(p) == base else Path(p).relative_to(base).as_posix()

    # read_paths opens every given path; discover opens the files it reports.
    if name == "read_paths":
        opened = [Path(p) for p in paths]
    else:
        opened = [Path(root) / f for f in result.files]
    top = None if root is None else Path(root)
    op = {"op": name, "tree": tree(base, top, opened)}
    op["root"] = None if root is None else rel(root)
    if name == "read_paths":
        op["paths"] = [rel(p) for p in paths]
    op["after"] = strip_prefix(state(result), prefix)
    op["prefix"] = prefix  # removed before the recording is written
    return op


def _resolve(orig):
    @functools.wraps(orig)
    def wrapper(*args, **kwargs):
        if R.depth or R.test is None:
            return _run(orig, *args, **kwargs)
        a = _bind(orig, args, kwargs)
        result = _run(orig, *args, **kwargs)
        q = a["qualifier"]
        query = {
            "api": a["api"],
            "name": a["name"],
            "qualifier": q if isinstance(q, str) else {"config": pairs(q)},
        }
        case = R.case_of_styles(a["styles"])
        if case is not None and case.open:
            prefix = case.ops[0].get("prefix")
            styles = [style(s) for s in a["styles"]]
            if prefix:
                styles = strip_prefix(styles, prefix)
            if styles == case.last["styles"]:
                key = json.dumps(query, sort_keys=True)
                if key not in case.resolved:
                    case.resolved.add(key)
                    res = resolution(result)
                    if prefix:
                        res = strip_prefix(res, prefix)
                    case.ops.append({"op": "resolve", **query, "result": res})
                return result
        if any(Path(s.clue.file).is_absolute() for s in a["styles"]):
            return result  # a temporary path cannot be recorded
        styles = [style(s) for s in a["styles"]]
        R.call("resolve_opt_out", {**query, "styles": styles}, resolution(result))
        return result

    return wrapper


def _pure(name, orig):
    @functools.wraps(orig)
    def wrapper(*args, **kwargs):
        if name == "best_match":
            _check_tie(orig, args, kwargs)
        if R.depth or R.test is None:
            return _run(orig, *args, **kwargs)
        a = _bind(orig, args, kwargs)
        result = _run(orig, *args, **kwargs)
        R.call(name, _pure_args(name, a), _pure_result(name, result))
        return result

    return wrapper


def _check_tie(orig, args, kwargs):
    a = _bind(orig, args, kwargs)
    ordered = sorted(a["qualifiers"])
    first = _run(orig, ordered, a["config"])
    last = _run(orig, ordered[::-1], a["config"])
    if first != last:
        R.errors.append(
            f"{R.test}: best_match({ordered}) depends on the set order: {first} or {last}"
        )


def _pure_args(name, a):
    out = {}
    for k, v in a.items():
        if k == "config":
            out[k] = pairs(v)
        elif k in ("qualifiers", "kinds"):
            out[k] = sorted(v)
        elif k == "path":
            out[k] = str(v)
        else:
            out[k] = v
    return out


def _pure_result(name, result):
    if name == "unchecked_qualifiers":
        return reasons(result)
    if isinstance(result, dict):
        return pairs(result)
    if isinstance(result, tuple):
        return list(result)
    return result


def install():
    """Wrap the functions of fma.signals. Call this before any other module
    imports names from it."""
    from fma import signals

    for name in READERS:
        setattr(signals, name, _reader(name, getattr(signals, name), signals))
    for name in ("discover", "read_paths"):
        setattr(signals, name, _paths(name, getattr(signals, name)))
    signals.resolve_opt_out = _resolve(signals.resolve_opt_out)
    for name in PURE:
        setattr(signals, name, _pure(name, getattr(signals, name)))


# --- pytest hooks -----------------------------------------------------------


class Plugin:
    @pytest.hookimpl(tryfirst=True)
    def pytest_collection_modifyitems(self, config, items):
        keep = [i for i in items if _file(i) in RECORDED_FILES]
        drop = [i for i in items if _file(i) not in RECORDED_FILES]
        if drop:
            config.hook.pytest_deselected(items=drop)
        items[:] = keep
        missing = set(RECORDED_FILES) - {_file(i) for i in keep}
        if missing:
            R.errors.append(f"not collected: {sorted(missing)}")
        # This hook runs first, so a later filter (-k, -m, --deselect, --lf)
        # removes tests from this set; sessionfinish finds them as not run.
        R.collected = {i.nodeid for i in keep}
        narrowed = [a for a in config.args if "::" in a]
        if narrowed:
            R.errors.append(f"selects single tests, not whole files: {narrowed}")

    @pytest.hookimpl(hookwrapper=True)
    def pytest_runtest_protocol(self, item, nextitem):
        R.item, R.test = item, item.nodeid
        R.cases.clear()
        yield
        R.item, R.test = None, None
        R.cases.clear()

    def pytest_runtest_logreport(self, report):
        if report.failed or report.skipped:
            R.errors.append(f"{report.nodeid}: {report.when} {report.outcome}")
        elif report.when == "call":
            R.passed.add(report.nodeid)

    def pytest_sessionfinish(self, session, exitstatus):
        from fma import signals

        # An interrupted or failed run holds only part of the cases, and the
        # Dart replay cannot see the missing ones. Keep the old recording.
        if exitstatus != pytest.ExitCode.OK:
            R.errors.append(f"pytest exited with {exitstatus!r}; not recorded")
            return
        # A partial run would drop the cases of the tests that did not run,
        # and the Dart replay would stop covering them without a failure.
        for nodeid in sorted(R.collected - R.passed):
            R.errors.append(f"{nodeid}: collected but did not pass; not recorded")
        for sample in SAMPLES:
            R.test = sample
            signals.discover(REPO / sample)
            R.test = None
            if not _replayable(R.tests.get(sample)):
                R.errors.append(f"{sample}: records nothing replayable")
        for nodeid in sorted(R.passed):
            recorded = _replayable(R.tests.get(nodeid))
            excluded = nodeid.split("[")[0] in EXCLUDED
            if not recorded and not excluded:
                R.errors.append(f"{nodeid}: records nothing replayable")
            if recorded and excluded:
                R.errors.append(f"{nodeid}: is in EXCLUDED but is replayable")
        ran = {nodeid.split("[")[0] for nodeid in R.passed}
        for test in sorted(set(EXCLUDED) - ran):
            R.errors.append(f"{test}: is in EXCLUDED but did not run")
        if R.errors:
            session.exitstatus = pytest.ExitCode.TESTS_FAILED
            return
        tests = {
            nodeid: {
                "calls": [entry["calls"][k] for k in sorted(entry["calls"])],
                "cases": [{"ops": _public(c.ops)} for c in entry["cases"]],
            }
            for nodeid, entry in sorted(R.tests.items())
            if _replayable(entry)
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
            terminalreporter.section("signals recorder")
            for e in R.errors:
                terminalreporter.line(e)
        else:
            terminalreporter.line(f"signals recorder: wrote {OUTPUT.relative_to(REPO)}")


def _file(item) -> str:
    return item.nodeid.split("::")[0]


def _public(ops):
    """The ops as written. Only the last reader op keeps the state after it,
    to keep the file small; a resolution keeps its own result."""
    last = max(i for i, op in enumerate(ops) if op["op"] != "resolve")
    return [
        {k: v for k, v in op.items() if k != "prefix" and (k != "after" or i == last)}
        for i, op in enumerate(ops)
    ]


def _replayable(entry) -> bool:
    return bool(entry and (entry["cases"] or entry["calls"]))
