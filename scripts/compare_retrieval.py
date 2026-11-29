"""Compare retrieval methods on the 15 evaluation questions.

Methods (2 x 2, plus the experiments in docs/retrieval-comparison.md):
  bm25                 keyword search over all snapshots
  embedding            dense search over all snapshots
  bm25+version         keyword search restricted to the target snapshot
  embedding+version    dense search restricted to the target snapshot

The multilingual run (#15) asks the same questions in English and Korean
(eval/questions_ko.jsonl) and adds three multilingual embedding models.

Scoring rules (gold chunk, wrong version) live in fma.evalset.

Outputs:
  results/retrieval/results.json   per question, per method
  results/retrieval/report.md      summary tables
  results/retrieval/multilingual/  the same for the multilingual run

Run: uv run scripts/compare_retrieval.py
"""

from __future__ import annotations

import json
from collections.abc import Callable
from pathlib import Path

from fma.corpus import Chunk, Index, load_chunks
from fma.dense import GEMMA, MODEL, Dense
from fma.evalset import (
    RRF_DEPTH,
    TARGET,
    doc_path,
    gold_sections,
    is_gold,
    is_wrong_version,
    load_questions,
    load_questions_ko,
    passes_label_filter,
    prf_query,
    rrf,
)

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "results" / "retrieval"

ML_OUT = OUT / "multilingual"

TOP_K = 10

Search = Callable[[str], list[tuple[float, Chunk]]]

# Multilingual embedding models (#15). MiniLM costs about the same as MODEL
# but reads only 128 tokens; mpnet reads 512 tokens, as MODEL does. Both are
# paraphrase models.
ML_MODELS = {
    "minilm": "sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2",
    "mpnet": "sentence-transformers/paraphrase-multilingual-mpnet-base-v2",
}
# A multilingual model trained for retrieval, with task prefixes (#46, see
# fma.dense.query_text). A first timing under heavy load estimated 9.5 hours
# for the whole corpus, so only the target snapshot is embedded and only the
# +version method is compared. Scores are per section, so this ranks like a
# filtered full index.
TARGET_ONLY_MODELS = {"gemma": GEMMA}
LANGUAGES = {"en": "영어 질문", "ko": "한국어 질문"}


# --- evaluation ----------------------------------------------------------------


def same_text_as_gold_revision(chunks: list[Chunk], chunk: Chunk, q) -> bool:
    twin = next(
        (
            c
            for c in chunks
            if c.snapshot_id == q.gold_snapshot
            and c.doc_key == chunk.doc_key
            and c.heading == chunk.heading
        ),
        None,
    )
    return twin is not None and twin.normalized == chunk.normalized


def label_filtered(search, chunks):
    """Rank every chunk, keep those that pass the version-label filter, and
    cut to TOP_K, so the filter sees the same candidates as the others."""

    def run(query):
        ranked = search(query, top_k=len(chunks))
        return [(s, c) for s, c in ranked if passes_label_filter(c)][:TOP_K]

    return run


def hybrid(bm25, dense, snapshots=None):
    """RRF of the BM25 and embedding rankings, each RRF_DEPTH deep."""

    def run(query):
        rankings = [
            bm25.search(query, snapshots=snapshots, top_k=RRF_DEPTH),
            dense.search(query, snapshots=snapshots, top_k=RRF_DEPTH),
        ]
        return rrf(rankings)[:TOP_K]

    return run


def bm25_prf(bm25, snapshots):
    """BM25 with pseudo-relevance feedback inside the same snapshot filter."""

    def run(query):
        return bm25.search(
            prf_query(bm25, query, snapshots), snapshots=snapshots, top_k=TOP_K
        )

    return run


def evaluate(questions, chunks, methods):
    rows = []
    for q in questions:
        sections = gold_sections(chunks, q)
        assert sections, f"{q.id}: no gold chunk in corpus"
        row = {
            "id": q.id,
            "question": q.question,
            "gold_snapshot": q.gold_snapshot,
            "gold_path": q.path,
            "gold_sections": sorted(sections),
            "methods": {},
        }
        for name, search in methods.items():
            ranked = search(q.question)
            rank = next(
                (i for i, (_, c) in enumerate(ranked, 1) if is_gold(c, q)), None
            )
            top = ranked[0][1] if ranked else None
            wrong = bool(top and is_wrong_version(top, q, sections))
            row["methods"][name] = {
                "rank": rank,
                "top1": (
                    {
                        "doc_id": top.doc_id,
                        "heading": top.heading,
                        "snapshot": top.snapshot_id,
                    }
                    if top
                    else None
                ),
                "top1_wrong_version": wrong,
                # Same section, same text, different snapshot: only metadata
                # can tell these apart.
                "top1_identical_text": bool(
                    wrong and same_text_as_gold_revision(chunks, top, q)
                ),
                "top3": [
                    f"{c.snapshot_id} {doc_path(c)} › {c.heading}"
                    for _, c in ranked[:3]
                ],
            }
        rows.append(row)
    return rows


def summarize(rows, names):
    summary = {}
    for name in names:
        ranks = [r["methods"][name]["rank"] for r in rows]
        n = len(ranks)
        summary[name] = {
            "hit@1": sum(1 for x in ranks if x == 1) / n,
            "hit@3": sum(1 for x in ranks if x and x <= 3) / n,
            "mrr@10": sum(1 / x for x in ranks if x) / n,
            "wrong_version@1": sum(
                r["methods"][name]["top1_wrong_version"] for r in rows
            )
            / n,
        }
    return summary


def summary_table(summary, names) -> list[str]:
    out = [
        "| 방식 | hit@1 | hit@3 | MRR@10 | 잘못된 판본@1 |",
        "| --- | --- | --- | --- | --- |",
    ]
    for name in names:
        s = summary[name]
        out.append(
            f"| {name} | {s['hit@1']:.2f} | {s['hit@3']:.2f} | {s['mrr@10']:.2f} | {s['wrong_version@1']:.2f} |"
        )
    return out


RANK_LEGEND = (
    "`-`는 10위 안에 정답이 없음을 뜻합니다. `*`는 1위가 내용이 다른 잘못된 판본, "
    "`=`는 1위가 내용은 같지만 판본이 다른 문서임을 뜻합니다."
)


def rank_table(rows, names) -> list[str]:
    out = [
        "| 질문 | 정답 판본 | " + " | ".join(names) + " |",
        "| --- | --- | " + " | ".join("---" for _ in names) + " |",
    ]
    for r in rows:
        cells = []
        for name in names:
            m = r["methods"][name]
            mark = (
                ("=" if m["top1_identical_text"] else "*")
                if m["top1_wrong_version"]
                else ""
            )
            cells.append((str(m["rank"]) if m["rank"] else "-") + mark)
        out.append(f"| {r['id']} | {r['gold_snapshot']} | " + " | ".join(cells) + " |")
    return out


def render(rows, summary, names) -> str:
    out = [
        "# 검색 방식 비교",
        "",
        f"질문 {len(rows)}개, 목표 버전 스냅샷 `{TARGET}`, 임베딩 모델 `{MODEL}`, BM25는 `fma.corpus.Index`.",
        "정답은 정해진 판본의 정해진 문서에서 정답 문장이 들어 있는 섹션입니다. "
        "잘못된 판본@1은 1위 결과가 같은 문서의 같은 섹션이지만 판본이 다른 경우의 비율입니다.",
        "",
        *summary_table(summary, names),
        "",
        "## 질문별 정답 순위",
        "",
        RANK_LEGEND,
        "",
        *rank_table(rows, names),
    ]
    out += ["", "## 질문", ""]
    out += [f"- {r['id']}: {r['question']}" for r in rows]
    return "\n".join(out) + "\n"


def render_multilingual(runs, names) -> str:
    models = {"embedding": MODEL, **ML_MODELS, **TARGET_ONLY_MODELS}
    out = [
        "# 다국어 검색 비교",
        "",
        f"같은 질문 15개를 영어와 한국어로 묻고, 같은 정답으로 채점했습니다. 목표 버전 스냅샷은 `{TARGET}`이고, "
        "BM25는 `fma.corpus.Index`입니다. 방식 이름에 들어간 임베딩 모델은 다음과 같습니다.",
        "",
        *(f"- `{name}`: `{model}`" for name, model in models.items()),
        "",
        *(
            f"`{name}+version` 열은 목표 버전 스냅샷만 임베딩한 인덱스로 계산했습니다. "
            f"그래서 필터가 없는 `{name}` 열은 없습니다."
            for name in TARGET_ONLY_MODELS
        ),
        "",
    ]
    for lang, label in LANGUAGES.items():
        out += [f"## {label}", "", *summary_table(runs[lang]["summary"], names), ""]
    for lang, label in LANGUAGES.items():
        out += [
            f"## {label}별 정답 순위",
            "",
            RANK_LEGEND,
            "",
            *rank_table(runs[lang]["questions"], names),
            "",
        ]
    out += ["## 질문", ""]
    for en, ko in zip(runs["en"]["questions"], runs["ko"]["questions"], strict=True):
        out += [f"- {en['id']}: {en['question']}", f"  - {ko['question']}"]
    return "\n".join(out) + "\n"


def with_version(name, search, target):
    return {
        name: lambda q: search(q, top_k=TOP_K),
        f"{name}+version": lambda q: search(q, snapshots=target, top_k=TOP_K),
    }


def write_json(path: Path, data) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(
        json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )


def main() -> None:
    chunks = load_chunks(ROOT)
    questions = load_questions()
    bm25 = Index(chunks)
    dense = Dense(chunks)
    target = {TARGET}
    methods = {
        "bm25": lambda q: bm25.search(q, top_k=TOP_K),
        "embedding": lambda q: dense.search(q, top_k=TOP_K),
        "bm25+version": lambda q: bm25.search(q, snapshots=target, top_k=TOP_K),
        "embedding+version": lambda q: dense.search(q, snapshots=target, top_k=TOP_K),
        "bm25+label": label_filtered(bm25.search, chunks),
        "embedding+label": label_filtered(dense.search, chunks),
        "hybrid": hybrid(bm25, dense),
        "hybrid+version": hybrid(bm25, dense, target),
        "bm25+prf+version": bm25_prf(bm25, target),
    }
    rows = evaluate(questions, chunks, methods)
    summary = summarize(rows, list(methods))
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "results.json").write_text(
        json.dumps(
            {
                "target": TARGET,
                "model": MODEL,
                "top_k": TOP_K,
                "summary": summary,
                "questions": rows,
            },
            ensure_ascii=False,
            indent=2,
        )
        + "\n",
        encoding="utf-8",
    )
    (OUT / "report.md").write_text(
        render(rows, summary, list(methods)), encoding="utf-8"
    )
    for name, s in summary.items():
        print(f"{name:18} " + "  ".join(f"{k}={v:.2f}" for k, v in s.items()))

    ml_methods: dict[str, Search] = {
        **with_version("bm25", bm25.search, target),
        **with_version("embedding", dense.search, target),
    }
    for name, model in ML_MODELS.items():
        ml_methods |= with_version(name, Dense(chunks, model=model).search, target)
    target_chunks = [c for c in chunks if c.snapshot_id == TARGET]
    target_only = {}
    for name, model in TARGET_ONLY_MODELS.items():
        target_only[name] = Dense(target_chunks, model=model)
        search = target_only[name].search
        ml_methods[f"{name}+version"] = lambda q, search=search: search(q, top_k=TOP_K)
    # Hybrid retrieval (#14) with the same RRF parameters: BM25 with the
    # default embedding, and BM25 with gemma (#45).
    ml_methods["hybrid+version"] = hybrid(bm25, dense, target)
    ml_methods["hybrid-gemma+version"] = hybrid(bm25, target_only["gemma"], target)
    names = list(ml_methods)
    runs = {}
    for lang, qs in (("en", questions), ("ko", load_questions_ko())):
        rows = evaluate(qs, chunks, ml_methods)
        runs[lang] = {"summary": summarize(rows, names), "questions": rows}
    write_json(
        ML_OUT / "results.json",
        {
            "target": TARGET,
            "models": {"embedding": MODEL, **ML_MODELS, **TARGET_ONLY_MODELS},
            "target_only_models": sorted(TARGET_ONLY_MODELS),
            "top_k": TOP_K,
            **runs,
        },
    )
    (ML_OUT / "report.md").write_text(
        render_multilingual(runs, names), encoding="utf-8"
    )
    for lang, run in runs.items():
        for name, s in run["summary"].items():
            print(
                f"{lang} {name:16} " + "  ".join(f"{k}={v:.2f}" for k, v in s.items())
            )


if __name__ == "__main__":
    main()
