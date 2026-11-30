import os

import pytest

# The recorder wraps fma.signals, so it must run before any module imports
# names from it (see signals_recorder.py).
if os.environ.get("FMA_RECORD_SIGNALS"):
    import signals_recorder

    signals_recorder.install()

    def pytest_configure(config):
        config.pluginmanager.register(signals_recorder.Plugin(), "signals_recorder")


from fma.corpus import CorpusMissing, default_index  # noqa: E402


@pytest.fixture(scope="session")
def index():
    try:
        return default_index()
    except CorpusMissing as e:
        pytest.skip(f"corpus not built: {e}")
