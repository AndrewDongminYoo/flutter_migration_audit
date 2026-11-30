"""The release-time evidence generator (scripts/extract_evidence.py)."""

import importlib.util
import re
import sys
from dataclasses import replace
from pathlib import Path

import pytest

from fma.evidence import accept, quote_for, resolve
from fma.rules import E, all_specs
from fma.versions import release_for, target_releases

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location(
    "extract_evidence", ROOT / "scripts" / "extract_evidence.py"
)
ee = importlib.util.module_from_spec(spec)
# The module defines a dataclass, which looks itself up in sys.modules.
sys.modules[spec.name] = ee
spec.loader.exec_module(ee)


@pytest.fixture(scope="module")
def extracted(index):
    return ee.extract(index.chunks, ee.load_docs())


PINNED_COMMIT = re.compile(r"/blob/([0-9a-f]{40})/")


def specs_by_key(target):
    return {s.key: s for s in all_specs(target)}


def test_generated_evidence_is_what_the_audit_accepts(index, extracted):
    records, absent = extracted
    targets = {t.snapshot_id: t for t in target_releases()}
    covered = {(r.target, r.spec_key) for r in records} | set(absent)
    assert covered == {
        (t.snapshot_id, s.key) for t in targets.values() for s in all_specs(t)
    }
    for r in records:
        target = targets[r.target]
        s = specs_by_key(target)[r.spec_key]
        assert accept(r.chunk, s, target)
        assert r.quote == quote_for(r.chunk, s.must_contain)
        assert r.later_correction == (s.snapshot == "later_correction")
        # A website revision is a commit; an API doc revision is a release
        # tag, which the pinned URL replaces with the tag's commit.
        commit = PINNED_COMMIT.search(r.pinned)
        assert commit, r.pinned
        if r.chunk.kind == "api":
            assert commit[1] == ee.tag_commit(r.chunk.revision)
        else:
            assert commit[1] == r.chunk.revision
        # The audit, through its retriever, cites the same chunk.
        ev = resolve(s, target, index)
        assert ev is not None, r
        assert (ev.quote, ev.heading, ev.url, ev.snapshot_id, ev.revision) == (
            r.quote,
            r.chunk.heading,
            r.chunk.url,
            r.chunk.snapshot_id,
            r.chunk.revision,
        )
    for target_id, key in absent:
        target = targets[target_id]
        assert resolve(specs_by_key(target)[key], target, index) is None


DART_TOKEN = re.compile(r"'(?:\\.|[^'\\])*'|//[^\n]*|[A-Za-z0-9_.]+|\S")


def dart_tokens(source: str) -> list[str]:
    """The tokens of a Dart file, without the layout and the trailing commas
    that `dart format` changes."""
    tokens = DART_TOKEN.findall(source)
    return [
        t
        for i, t in enumerate(tokens)
        if not (t == "," and i + 1 < len(tokens) and tokens[i + 1] in ")]}")
    ]


def test_committed_dart_file_is_current(extracted):
    committed = ee.OUTPUT.read_text(encoding="utf-8")
    assert dart_tokens(committed) == dart_tokens(ee.render(*extracted))


def test_dart_tokens_ignore_layout_only():
    assert dart_tokens("f(\n  a: 'x y',\n)") == dart_tokens("f(a:\n 'x y')")
    assert dart_tokens("f(a: 'x y')") != dart_tokens("f(a: 'x  y')")


def test_sentence_that_does_not_exist_fails(index):
    target = release_for("3.27.0")
    missing = replace(
        E["edge_default"], must_contain="This sentence is not in the docs"
    )
    with pytest.raises(ee.ExtractionError, match="edge_default.*found none"):
        ee.extract(index.chunks, ee.load_docs(), [target], lambda _: [missing])


def test_expected_absent_spec_that_matches_fails(index):
    target = release_for("3.27.0")
    with pytest.raises(ee.ExtractionError, match="expected no evidence"):
        ee.extract(
            index.chunks,
            ee.load_docs(),
            [target],
            lambda _: [E["edge_default"]],
            {("flutter-3.27", "edge_default")},
        )


def test_dart_string_escapes():
    assert ee.dart_string("won't $x \\ \n") == "'won\\'t \\$x \\\\ \\n'"
