"""SystemUiMode findings quote the docs without asserting that Android ignores
the mode (issue #41). On the emulators in #40, immersiveSticky still hid the
bars and manual showed them again, for targetSdk 35 without an opt-out and for
targetSdk 36; what changed is that the hidden-bar screen drew into the display
cutout."""

from pathlib import Path

import pytest

from fma.rules import AFFECTED, audit
from fma.signals import discover

SAMPLES = Path(__file__).resolve().parents[1] / "samples"

CASES = [
    ("3.24.5", "3.27.1", "player_default", "must migrate using the instructions in"),
    (
        "3.32.5",
        "3.35.1",
        "player_opt_out",
        "then the Android system will ignore this value",
    ),
]


@pytest.mark.parametrize("cur,tgt,sample,quote", CASES)
@pytest.mark.parametrize("mode", ["immersiveSticky", "manual"])
def test_mode_finding_attributes_the_claim_to_the_docs(
    index, cur, tgt, sample, quote, mode
):
    report = audit(cur, tgt, discover(SAMPLES / sample), index)
    f = next(f for f in report.findings if f.key == f"ui_mode_{mode}")
    assert f.verdict == AFFECTED
    assert any(quote in e.quote for e in f.evidence)
    assert f.reason.startswith("Flutter 문서는"), f.reason
    for asserted in ("동작하지 않습니다.", "값을 무시하고,"):
        assert asserted not in f.reason, f.reason
    assert "컷아웃" in f.reason, f.reason
    # A Latin identifier cannot take a particle reliably; "모드를" can.
    assert (
        f"SystemUiMode.{mode}를" not in f.reason
        and f"SystemUiMode.{mode}을" not in f.reason
    )
    [test] = f.tests
    assert "컷아웃" in test and "다시 보이는지" in test, test
