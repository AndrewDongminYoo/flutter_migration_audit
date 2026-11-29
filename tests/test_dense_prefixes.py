"""Task prefixes for embedding models that expect them (#46).

fastembed passes text to the model unchanged (its query_embed and
passage_embed only call embed), so Dense adds the prefixes that the model
descriptions ask for. Models without a prefix keep their text, so their
cached index files keep their names."""

from fma.corpus import Chunk
from fma.dense import GEMMA, MAX_CHARS, MODEL, cache_path, passage_text, query_text


def chunk(title="Title", heading="Heading", text="Body text."):
    return Chunk("c", "s:doc.md", "s", "guide", title, heading, text, "", "")


def test_default_model_text_is_unchanged():
    c = chunk()
    assert passage_text(c) == "Title\nHeading\nBody text."
    assert passage_text(c, MODEL) == passage_text(c)
    assert query_text("why?", MODEL) == "why?"


def test_default_model_cache_name_is_unchanged(tmp_path):
    # Pinned from the format before prefixes existed: the CLI index must not
    # be rebuilt because of this change.
    assert cache_path([chunk()], MODEL, tmp_path).name == (
        "BAAI__bge-small-en-v1.5-95579061fe99bd7e.npy"
    )


def test_gemma_uses_its_retrieval_prefixes():
    assert query_text("why?", GEMMA) == "task: search result | query: why?"
    assert passage_text(chunk(), GEMMA) == "title: Title | text: Heading\nBody text."
    assert passage_text(chunk(title=""), GEMMA).startswith("title: none | text: ")


def test_prefixed_passages_are_cut_to_the_same_length():
    long = chunk(text="x" * (MAX_CHARS * 2))
    assert len(passage_text(long, GEMMA)) == MAX_CHARS
