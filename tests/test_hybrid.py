"""Hybrid retrieval and query expansion for the retrieval comparison (#14)."""

from fma.corpus import Chunk, Index
from fma.evalset import prf_query, rrf


def chunk(chunk_id: str, text: str = "") -> Chunk:
    return Chunk(chunk_id, f"s:{chunk_id}", "s", "guide", "", "", text, "", "")


def test_rrf_rewards_items_found_by_both_rankings():
    a, b, c = chunk("a"), chunk("b"), chunk("c")
    fused = rrf([[(9, a), (8, b)], [(9, b), (8, c)]], k=60)
    assert [x.chunk_id for _, x in fused] == ["b", "a", "c"]
    assert fused[0][0] == 1 / 62 + 1 / 61


def test_rrf_breaks_ties_by_chunk_id():
    a, b = chunk("a"), chunk("b")
    fused = rrf([[(1, b)], [(1, a)]], k=60)
    assert [x.chunk_id for _, x in fused] == ["a", "b"]


def test_prf_adds_frequent_feedback_terms_and_keeps_the_query_twice():
    index = Index(
        [
            chunk("1", "opt out temporary workaround temporary"),
            chunk("2", "unrelated words here"),
        ]
    )
    expanded = prf_query(index, "permanent opt out", fb_docs=2, fb_terms=2)
    terms = expanded.split()
    assert terms[:6] == ["permanent", "opt", "out"] * 2
    assert terms[6:] == ["temporary", "workaround"]
