import os

import pytest

# The recorders wrap fma.signals and fma.rules.audit, so they must run before
# any module imports names from them (see signals_recorder.py and
# rules_recorder.py). fma.rules imports from fma.signals, so signals go first.
if os.environ.get("FMA_RECORD_SIGNALS"):
    import rules_recorder
    import signals_recorder

    signals_recorder.install()
    rules_recorder.install()

    def pytest_configure(config):
        config.pluginmanager.register(signals_recorder.Plugin(), "signals_recorder")
        config.pluginmanager.register(rules_recorder.Plugin(), "rules_recorder")


from fma.corpus import CorpusMissing, default_index  # noqa: E402


@pytest.fixture(scope="session")
def index():
    try:
        return default_index()
    except CorpusMissing as e:
        pytest.skip(f"corpus not built: {e}")
