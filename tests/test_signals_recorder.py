"""The recorder writes values as the Dart replay writes them."""

from signals_recorder import big_int


def test_big_int_matches_the_dart_json_of_a_target_sdk():
    # Dart's `_bigJson` keeps a value that fits in int64 as a number.
    assert big_int(None) is None
    assert big_int(35) == 35
    assert big_int(2**63 - 1) == 2**63 - 1
    assert big_int(2**63) == "9223372036854775808"
    assert big_int(99999999999999999999) == "99999999999999999999"
