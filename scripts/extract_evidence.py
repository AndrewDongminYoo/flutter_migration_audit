"""Write the edge-to-edge evidence of every spec into a Dart file.

The Dart CLI has no corpus and no retriever. It reads the evidence that this
script extracts at release time:

  lib/src/data/edge_to_edge_evidence.g.dart

For every supported target release, the script walks `all_specs` and scans the
chunks of the required snapshot for the spec's `must_contain` (and `heading`)
with `fma.evidence.accept`. It does not rank candidates, so the output depends
only on the corpus. A spec must match exactly one chunk. The pairs in
EXPECTED_ABSENT must match none; they are written to the Dart file as such.
Any other result makes the script fail.

Run it after scripts/fetch_snapshots.py and scripts/fetch_api_docs.py, then
run `dart format` on the output.
"""

from __future__ import annotations

import json
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

from fma.corpus import MANIFESTS, Chunk, load_chunks
from fma.evidence import Spec, accept, quote_for, required_snapshot
from fma.rules import all_specs
from fma.versions import Release, target_releases

ROOT = Path(__file__).resolve().parent.parent
OUTPUT = ROOT / "lib" / "src" / "data" / "edge_to_edge_evidence.g.dart"
WEBSITE_CLONE = ROOT / "data" / "raw" / "website.git"
FLUTTER_CLONE = ROOT / "data" / "raw" / "flutter.git"
# The same roots as scripts/fetch_snapshots.py: the content moved in 2026.
CONTENT_ROOTS = ("sites/docs/src/content/", "src/content/")

# (target snapshot, spec key) pairs that have no evidence in the docs.
EXPECTED_ABSENT = {
    # A probe: the docs do not say how overlay colors behave under
    # edge-to-edge, and the overlay color rule reports that absence.
    ("flutter-3.27", "overlay_color_edge"),
    ("flutter-3.35", "overlay_color_edge"),
    # all_specs lists one spec per SystemUiMode, but the rules never request
    # the edgeToEdge one: an app that sets edgeToEdge cites already_migrated.
    ("flutter-3.27", "mode_edgeToEdge"),
    ("flutter-3.35", "mode_ignored_edgeToEdge"),
}


class ExtractionError(RuntimeError):
    pass


@dataclass(frozen=True)
class Record:
    target: str
    spec_key: str
    chunk: Chunk
    quote: str
    pinned: str
    later_correction: bool


def load_docs(root: Path = ROOT) -> dict[str, dict]:
    docs = {}
    for manifest in MANIFESTS:
        path = root / "data" / "manifest" / manifest
        for line in path.open(encoding="utf-8"):
            doc = json.loads(line)
            docs[doc["doc_id"]] = doc
    return docs


def website_path(commit: str, rel: str) -> str:
    """The repository path of a website doc at `commit`, read from the clone
    that scripts/fetch_snapshots.py made."""
    found = subprocess.run(
        ["git", "-C", str(WEBSITE_CLONE), "ls-tree", "--name-only", commit, "--"]
        + [root + rel for root in CONTENT_ROOTS],
        check=True,
        capture_output=True,
        text=True,
    ).stdout.split()
    if len(found) != 1:
        raise ExtractionError(f"{rel} at {commit}: found {found or 'no file'}")
    return found[0]


def tag_commit(tag: str) -> str:
    """The commit of a flutter/flutter release tag, read from the clone that
    scripts/fetch_api_docs.py made. A tag can move; a commit cannot."""
    return subprocess.run(
        ["git", "-C", str(FLUTTER_CLONE), "rev-parse", f"refs/tags/{tag}^{{commit}}"],
        check=True,
        capture_output=True,
        text=True,
    ).stdout.strip()


def pinned_url(doc: dict) -> str:
    if doc["source"] == "flutter/website":
        path = website_path(doc["commit"], doc["path"])
        return f"https://github.com/flutter/website/blob/{doc['commit']}/{path}"
    if doc["source"] == "flutter/flutter":
        commit = tag_commit(doc["tag"])
        return f"https://github.com/flutter/flutter/blob/{commit}/{doc['source_path']}"
    raise ExtractionError(f"{doc['doc_id']}: unknown source {doc['source']}")


def matches(chunks: list[Chunk], spec: Spec, target: Release) -> list[Chunk]:
    snapshot = required_snapshot(spec, target)
    return [
        c
        for c in chunks
        if c.snapshot_id == snapshot
        and (spec.kinds is None or c.kind in spec.kinds)
        and accept(c, spec, target)
    ]


def extract(
    chunks: list[Chunk],
    docs: dict[str, dict],
    targets: list[Release] | None = None,
    specs_for=all_specs,
    expected_absent: set[tuple[str, str]] = EXPECTED_ABSENT,
) -> tuple[list[Record], list[tuple[str, str]]]:
    """Return the evidence records and the absent (target, spec key) pairs."""
    records, absent, errors = [], [], []
    for target in targets or target_releases():
        seen = set()
        for spec in specs_for(target):
            pair = (target.snapshot_id, spec.key)
            if spec.key in seen:
                errors.append(f"{pair}: spec key is not unique")
                continue
            seen.add(spec.key)
            found = matches(chunks, spec, target)
            if pair in expected_absent:
                if found:
                    errors.append(
                        f"{pair}: expected no evidence, found "
                        + ", ".join(c.chunk_id for c in found)
                    )
                absent.append(pair)
                continue
            if len(found) != 1:
                errors.append(
                    f"{pair}: expected one chunk with {spec.must_contain!r}, found "
                    + (", ".join(c.chunk_id for c in found) or "none")
                )
                continue
            chunk = found[0]
            records.append(
                Record(
                    target=target.snapshot_id,
                    spec_key=spec.key,
                    chunk=chunk,
                    quote=quote_for(chunk, spec.must_contain),
                    pinned=pinned_url(docs[chunk.doc_id]),
                    later_correction=spec.snapshot == "later_correction",
                )
            )
    if errors:
        raise ExtractionError("\n".join(errors))
    return records, absent


def dart_string(value: str) -> str:
    escaped = (
        value.replace("\\", "\\\\")
        .replace("'", "\\'")
        .replace("$", "\\$")
        .replace("\n", "\\n")
    )
    return f"'{escaped}'"


def render(records: list[Record], absent: list[tuple[str, str]]) -> str:
    targets = list(dict.fromkeys([r.target for r in records] + [t for t, _ in absent]))
    out = [
        "// GENERATED by scripts/extract_evidence.py from the docs corpus. Do not edit by hand.",
        "",
        "import '../edge_to_edge/doc_evidence.dart';",
        "",
        "/// Evidence for each spec, by target docs snapshot and spec key.",
        "const edgeToEdgeEvidence = <String, Map<String, DocEvidence>>{",
    ]
    for target in targets:
        out.append(f"  {dart_string(target)}: {{")
        for r in (r for r in records if r.target == target):
            c = r.chunk
            out += [
                f"    {dart_string(r.spec_key)}: DocEvidence(",
                f"      specKey: {dart_string(r.spec_key)},",
                f"      quote: {dart_string(r.quote)},",
                f"      title: {dart_string(c.title)},",
                f"      heading: {dart_string(c.heading)},",
                f"      url: {dart_string(c.url)},",
                f"      pinned: {dart_string(r.pinned)},",
                f"      snapshotId: {dart_string(c.snapshot_id)},",
                f"      revision: {dart_string(c.revision)},",
                f"      laterCorrection: {'true' if r.later_correction else 'false'},",
                "    ),",
            ]
        out.append("  },")
    out += [
        "};",
        "",
        "/// Spec keys with no evidence in the docs, by target docs snapshot.",
        "const edgeToEdgeNoEvidence = <String, List<String>>{",
    ]
    for target in targets:
        keys = ", ".join(dart_string(k) for t, k in absent if t == target)
        out.append(f"  {dart_string(target)}: [{keys}],")
    out.append("};")
    return "\n".join(out) + "\n"


def main() -> int:
    try:
        records, absent = extract(load_chunks(), load_docs())
    except ExtractionError as e:
        print(f"extract_evidence: {e}", file=sys.stderr)
        return 1
    OUTPUT.write_text(render(records, absent), encoding="utf-8")
    print(
        f"Wrote {len(records)} evidence records and {len(absent)} absent specs "
        f"to {OUTPUT.relative_to(ROOT)}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
