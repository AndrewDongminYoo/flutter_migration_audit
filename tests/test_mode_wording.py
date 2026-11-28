"""SystemUiMode findings quote the docs without asserting that Android ignores
the mode (issue #41). On the emulators in #40, immersiveSticky still hid the
bars and manual showed the requested bars, for targetSdk 35 without an opt-out
and for targetSdk 36. The report therefore attributes the claim to the docs
and asks for a device check that does not predict the result."""

from pathlib import Path

import pytest

from fma.rules import AFFECTED, audit, mode_test
from fma.signals import discover

SAMPLES = Path(__file__).resolve().parents[1] / "samples"

CASES = [
    (
        "3.24.5",
        "3.27.1",
        "player_default",
        "must migrate using the instructions in",
        "Android 15(API 35)",
    ),
    (
        "3.32.5",
        "3.35.1",
        "player_opt_out",
        "then the Android system will ignore this value",
        "Android 16(API 36)",
    ),
]


@pytest.mark.parametrize("cur,tgt,sample,quote,device", CASES)
@pytest.mark.parametrize("mode", ["immersiveSticky", "manual"])
def test_mode_finding_attributes_the_claim_to_the_docs(
    index, cur, tgt, sample, quote, device, mode
):
    report = audit(cur, tgt, discover(SAMPLES / sample), index)
    f = next(f for f in report.findings if f.key == f"ui_mode_{mode}")
    assert f.verdict == AFFECTED
    assert any(quote in e.quote for e in f.evidence)
    assert f.reason.startswith("Flutter 문서는"), f.reason
    # Neither the docs' claim nor an untested side effect is stated as fact.
    for asserted in ("동작하지 않습니다.", "값을 무시하고,", "그려집니다."):
        assert asserted not in f.reason, f.reason
    assert "기기에서 확인" in f.reason, f.reason
    # A Latin identifier cannot take a particle reliably; "모드를" can.
    assert (
        f"SystemUiMode.{mode}를" not in f.reason
        and f"SystemUiMode.{mode}을" not in f.reason
    )
    assert f.tests == [mode_test(device, mode)]


@pytest.mark.parametrize("mode", ["leanBack", "immersive", "immersiveSticky"])
def test_hiding_modes_ask_whether_bars_hide_and_how_far_content_draws(mode):
    test = mode_test("Android 16(API 36)", mode)
    assert "숨는지" in test and "컷아웃" in test, test
    assert "다시 보이는지" not in test, test


def test_manual_asks_whether_the_requested_bars_show():
    """Local review: manual shows the requested overlays; it hides nothing."""
    test = mode_test("Android 16(API 36)", "manual")
    assert "숨는지" not in test, test
    assert "지정한 시스템 바" in test and "보이는지" in test, test
