"""Drive the real window offscreen, with a fake Makefile standing in for the
toolchain and a fake programmer standing in for the board."""
import sys

from conftest import wait_until
from fpga_ide import tools
from fpga_ide.mainwindow import MainWindow

FAKE_MAKEFILE = """\
PROJECT = demo
all: demo.bit
demo.bit: demo.v
\t@echo "demo.v:3: ERROR: syntax error, unexpected ';'"
\t@false
clean:
\t@echo cleaned
"""


def make_project(tmp_path, makefile=FAKE_MAKEFILE):
    (tmp_path / "Makefile").write_text(makefile)
    (tmp_path / "demo.v").write_text("module demo;\n\nwire x;;\nendmodule\n")
    return tmp_path


def test_build_error_is_clickable(app, tmp_path, monkeypatch):
    monkeypatch.setenv("NEXTPNR_XILINX_DIR", "/fake")
    monkeypatch.setenv("PRJXRAY_DB_DIR", "/fake")
    w = MainWindow(make_project(tmp_path))
    assert w.current_editor().path.name == "demo.v"
    w.build()
    wait_until(lambda: not w.runner.busy() and not w._pending)
    assert w.problems.count() == 1
    assert "failed" in w.log.toPlainText()
    w.current_editor().goto_line(1)
    w._problem_activated(w.problems.item(0))
    assert w.current_editor().textCursor().blockNumber() == 2
    w.close()


def test_program_builds_then_programs(app, tmp_path, monkeypatch):
    monkeypatch.setenv("NEXTPNR_XILINX_DIR", "/fake")
    monkeypatch.setenv("PRJXRAY_DB_DIR", "/fake")
    mk = "PROJECT = demo\nall:\n\t@touch demo.bit\n"
    w = MainWindow(make_project(tmp_path, mk))
    monkeypatch.setattr(tools, "program_command",
                        lambda bit, p: ([sys.executable, "-c", f"print('programmed', {str(bit)!r})"], False))
    w.program()
    wait_until(lambda: not w.runner.busy() and not w._pending)
    out = w.log.toPlainText()
    assert "programmed" in out and "demo.bit" in out
    assert "✔ Program (jtagprog) finished" in out
    w.close()


def test_unsaved_edit_is_saved_before_build(app, tmp_path, monkeypatch):
    monkeypatch.setenv("NEXTPNR_XILINX_DIR", "/fake")
    monkeypatch.setenv("PRJXRAY_DB_DIR", "/fake")
    w = MainWindow(make_project(tmp_path, "all:\n\t@cat demo.v\n"))
    ed = w.open_file(tmp_path / "demo.v")
    ed.selectAll()
    ed.insertPlainText("module changed; endmodule\n")
    assert ed.is_dirty()
    w.build()
    wait_until(lambda: not w.runner.busy() and not w._pending)
    assert "module changed" in w.log.toPlainText()
    w.close()
