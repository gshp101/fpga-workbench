import os
import sys
from pathlib import Path

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pytest
from PySide6.QtWidgets import QApplication


@pytest.fixture(autouse=True)
def private_settings(tmp_path, monkeypatch):
    monkeypatch.setenv("FPGA_IDE_SETTINGS", str(tmp_path / "settings.ini"))


@pytest.fixture(scope="session")
def app():
    return QApplication.instance() or QApplication([])


def wait_until(cond, timeout=10.0):
    import time
    end = time.time() + timeout
    while not cond():
        QApplication.processEvents()
        if time.time() > end:
            raise TimeoutError
        time.sleep(0.01)
