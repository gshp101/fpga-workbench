"""The Lessons panel inside the real window: start a lesson, check it, read
the result. One test uses a fake checker, so it runs anywhere; the other
runs the real one and needs verilator on PATH."""
import shutil
import sys

import pytest
from PySide6.QtWidgets import QMessageBox

from conftest import wait_until
from fpga_ide.mainwindow import MainWindow
from lessons import catalog
from lessons import check as lesson_check


@pytest.fixture
def window(app, tmp_path, monkeypatch):
    monkeypatch.setenv("FPGA_LESSONS_WORK", str(tmp_path / "my-lessons"))
    monkeypatch.setenv("NEXTPNR_XILINX_DIR", "/fake")      # pretend we're in the toolchain shell
    monkeypatch.setenv("PRJXRAY_DB_DIR", "/fake")
    w = MainWindow(catalog.LESSONS / "01-wires" / "project")
    yield w
    w.close()


def wait_for_check(w):
    wait_until(lambda: w._checking is None and not w.runner.busy() and not w._pending, timeout=120)


def test_start_lesson_opens_the_project(window, tmp_path):
    p = window.lesson_panel
    p.select(1)
    assert p.current().id == "02-gates"
    assert p.b_start.text() == "Start Lesson" and not p.b_check.isEnabled()
    p.start_current()
    work = tmp_path / "my-lessons" / "02-gates"
    assert window.project_dir == work.resolve()
    assert window.current_editor().path == (work / "gates.v").resolve()
    assert p.b_start.text() == "Open My Project" and p.b_check.isEnabled()


def test_hints_and_solution(window, monkeypatch):
    p = window.lesson_panel
    p.select(0)
    n = len(p.current().hints)
    p.show_next_hint()
    assert "Hint 1." in p.text.toPlainText() and "Hint 2." not in p.text.toPlainText()
    assert p.b_hint.text() == f"Hint ({n - 1} left)"
    monkeypatch.setattr(QMessageBox, "question", lambda *a, **k: QMessageBox.StandardButton.Yes)
    p.show_solution()
    ed = window.current_editor()
    assert ed.isReadOnly() and ed.path == p.current().solution("wires.v").resolve()
    assert "(solution)" in window.tabs.tabText(window.tabs.currentIndex())


def test_check_with_a_fake_checker(window, tmp_path, monkeypatch):
    fake = tmp_path / "fake_check.py"
    fake.write_text("print('TEST every combination')\nprint('FAIL with SW1..0=01, LD3..0 should be 0001, got 0000')\n"
                    "print('RESULT FAIL 1 of 64 checks failed')\n")
    monkeypatch.setattr(lesson_check, "compile_command", lambda lesson, work: [sys.executable, "-c", "print('compiled')"])
    monkeypatch.setattr(lesson_check, "exe_path", lambda work: fake)
    p = window.lesson_panel
    p.select(0)
    orig_run = window._run
    def run(*steps):
        steps = [(t, [sys.executable, str(fake)] if a[0] == str(fake) else a, *rest) for t, a, *rest in steps]
        orig_run(*steps)
    monkeypatch.setattr(window, "_run", run)
    p.request_check()
    wait_for_check(window)
    assert "Not yet" in p.result.text() and "should be 0001" in p.result.text()
    assert "1 of 64 checks failed" in p.result.text()
    assert not p.progress.passed("01-wires")

    fake.write_text("print('RESULT PASS 64 checks')\n")
    p.request_check()
    wait_for_check(window)
    assert "Passed" in p.result.text()
    assert p.progress.passed("01-wires") and p.combo.itemText(0).startswith("✔")


@pytest.mark.skipif(shutil.which("verilator") is None, reason="verilator not on PATH")
def test_check_for_real(window, tmp_path):
    p = window.lesson_panel
    p.select(0)
    p.start_current()
    p.request_check()                      # the starter: fails
    wait_for_check(window)
    assert "Not yet" in p.result.text()
    work = tmp_path / "my-lessons" / "01-wires"
    ed = window.current_editor()
    ed.selectAll()
    ed.insertPlainText((catalog.LESSONS / "01-wires" / "solution" / "wires.v").read_text())
    p.request_check()                      # saves the editor first, then passes
    wait_for_check(window)
    assert "Passed" in p.result.text(), window.log.toPlainText()[-2000:]
    assert catalog.Progress(work.parent).passed("01-wires")

    # A syntax error shows up in Problems and the panel says it didn't compile.
    ed.selectAll()
    ed.insertPlainText("module wires(input wire [1:0] sw, input wire [3:0] btn, output wire [3:0] led);\n"
                       "assign led = ;\nendmodule\n")
    p.request_check()
    wait_for_check(window)
    assert "didn't compile" in p.result.text()
    assert any("wires.v" in window.problems.item(i).text() for i in range(window.problems.count()))
