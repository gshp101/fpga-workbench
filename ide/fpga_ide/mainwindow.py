"""The IDE window: project files and lessons on the left, editors in the
middle, tool output and problems at the bottom, the simulated board and HDMI
monitor on the right, Build / Program / Simulate on the toolbar."""

import os
from pathlib import Path

from PySide6.QtCore import QDir, QSettings, Qt, Signal
from PySide6.QtGui import (
    QAction, QActionGroup, QColor, QFontDatabase, QKeySequence, QTextCharFormat, QTextCursor,
)
from PySide6.QtWidgets import (
    QDockWidget, QFileDialog, QFileSystemModel, QInputDialog, QLabel,
    QListWidget, QListWidgetItem, QMainWindow, QMessageBox, QPlainTextEdit, QStyle,
    QTabWidget, QTreeView,
)

from . import tools
from .editor import CodeEditor
from .lessonpanel import LessonPanel
from .runner import EnvCapture, Runner
from .simpanel import MonitorView, SimPanel
from .waveview import WaveView
from boardsim import build as simbuild
from lessons import catalog as lesson_catalog
from lessons import check as lesson_check

ERROR_COLOR = QColor("#e5484d")
WARN_COLOR = QColor("#d98c1a")
INFO_COLOR = QColor("#3d7bd9")


class LogView(QPlainTextEdit):
    """Tool output.  Click a line that names file.v:12 to jump there."""
    location_clicked = Signal(str, int)

    def __init__(self):
        super().__init__()
        self.setReadOnly(True)
        self.setMaximumBlockCount(50000)
        self.setLineWrapMode(QPlainTextEdit.LineWrapMode.NoWrap)
        self.setFont(QFontDatabase.systemFont(QFontDatabase.SystemFont.FixedFont))

    def append_line(self, text, color=None, bold=False):
        cursor = self.textCursor()
        cursor.movePosition(QTextCursor.MoveOperation.End)
        fmt = QTextCharFormat()
        if color is not None:
            fmt.setForeground(color)
        if bold:
            fmt.setFontWeight(700)
        if not self.document().isEmpty():
            cursor.insertText("\n", fmt)
        cursor.insertText(text, fmt)
        self.verticalScrollBar().setValue(self.verticalScrollBar().maximum())

    def mouseReleaseEvent(self, event):
        super().mouseReleaseEvent(event)
        if self.textCursor().hasSelection():
            return
        line = self.cursorForPosition(event.position().toPoint()).block().text()
        file, num = tools.location(line)
        if file:
            self.location_clicked.emit(file, num)


class MainWindow(QMainWindow):
    def __init__(self, project=None):
        super().__init__()
        ini = os.environ.get("FPGA_IDE_SETTINGS")     # tests point this at a temp file
        self.settings = QSettings(ini, QSettings.Format.IniFormat) if ini else QSettings("fpga-workbench", "ide")
        self.project_dir = None
        self.toolchain_env = None
        self.runner = Runner(self)
        self.runner.line.connect(self._on_tool_line)
        self.runner.finished.connect(self._on_tool_finished)
        self.env_capture = EnvCapture(self)
        self.env_capture.done.connect(self._on_env_ready)
        self._pending = []           # steps queued behind the current one
        self._waiting_for_env = []   # steps waiting for the toolchain env
        self._checking = None        # the Lesson being checked, while a check runs
        self._check_lines = []       # the checker's output so far

        self._build_ui()
        self.resize(1200, 800)
        geo = self.settings.value("geometry")
        if geo is not None:
            self.restoreGeometry(geo)

        start = project or self.settings.value("project") or tools.TEMPLATE
        if Path(start).is_dir():
            self.open_project(Path(start))
        # New to the IDE, or working on a lesson: show the Lessons tab.
        if self.lesson_panel.current() is not None and (
                not self.settings.value("lessons_seen") or self._project_lesson() is not None):
            self.lessons_dock.raise_()
        self.settings.setValue("lessons_seen", 1)
        self._update_actions()

    # ---- UI ----------------------------------------------------------------

    def _build_ui(self):
        st = self.style()
        icon = lambda name: st.standardIcon(getattr(QStyle.StandardPixmap, name))

        # Editors
        self.tabs = QTabWidget()
        self.tabs.setTabsClosable(True)
        self.tabs.setMovable(True)
        self.tabs.setDocumentMode(True)
        self.tabs.tabCloseRequested.connect(self.close_tab)
        self.tabs.currentChanged.connect(lambda _: self._update_actions())
        self.setCentralWidget(self.tabs)

        # Project tree
        self.fs = QFileSystemModel(self)
        self.fs.setFilter(QDir.Filter.AllDirs | QDir.Filter.Files | QDir.Filter.NoDotAndDotDot)
        self.fs.setNameFilters(["*.v", "*.sv", "*.vh", "*.svh", "*.xdc", "Makefile", "*.mk",
                                "*.md", "*.txt", "*.bit", "*.py", "*.tcl", "*.vcd", "*.mem"])
        self.fs.setNameFilterDisables(False)
        self.tree = QTreeView()
        self.tree.setModel(self.fs)
        self.tree.setHeaderHidden(True)
        for col in (1, 2, 3):
            self.tree.hideColumn(col)
        self.tree.activated.connect(self._tree_activated)
        dock = QDockWidget("Project", self)
        dock.setObjectName("project")
        dock.setWidget(self.tree)
        self.addDockWidget(Qt.DockWidgetArea.LeftDockWidgetArea, dock)
        project_dock = dock

        # Lessons, in a tab next to the project files (lessons/ and lessonpanel.py)
        work = os.environ.get("FPGA_LESSONS_WORK")     # tests point this at a temp folder
        self.lesson_panel = LessonPanel(Path(work) if work else lesson_catalog.WORK)
        self.lesson_panel.open_project.connect(self.open_lesson_project)
        self.lesson_panel.open_solution.connect(self.open_solution)
        self.lesson_panel.check_requested.connect(self.check_lesson)
        self.lessons_dock = QDockWidget("Lessons", self)
        self.lessons_dock.setObjectName("lessons")
        self.lessons_dock.setWidget(self.lesson_panel)
        self.addDockWidget(Qt.DockWidgetArea.LeftDockWidgetArea, self.lessons_dock)
        self.tabifyDockWidget(project_dock, self.lessons_dock)
        self.resizeDocks([project_dock], [380], Qt.Orientation.Horizontal)

        # Output + problems
        self.log = LogView()
        self.log.location_clicked.connect(self.open_location)
        self.problems = QListWidget()
        self.problems.itemActivated.connect(self._problem_activated)
        self.bottom = QTabWidget()
        self.bottom.setDocumentMode(True)
        self.bottom.addTab(self.log, "Output")
        self.bottom.addTab(self.problems, "Problems")
        dock = QDockWidget("Tools", self)
        dock.setObjectName("tools")
        dock.setWidget(self.bottom)
        self.addDockWidget(Qt.DockWidgetArea.BottomDockWidgetArea, dock)
        self.resizeDocks([dock], [260], Qt.Orientation.Vertical)

        # Simulator: the board, and the monitor on its HDMI OUT
        self.monitor = MonitorView()
        self.sim_panel = SimPanel(self.monitor)
        self.sim_panel.log.connect(self._on_sim_line)
        self.sim_panel.waveform_ready.connect(self.open_file)
        self.sim_panel.state_changed.connect(self._update_actions)
        self.board_dock = QDockWidget("Board (simulated)", self)
        self.board_dock.setObjectName("board")
        self.board_dock.setWidget(self.sim_panel)
        self.addDockWidget(Qt.DockWidgetArea.RightDockWidgetArea, self.board_dock)
        self.monitor_dock = QDockWidget("HDMI Monitor (simulated)", self)
        self.monitor_dock.setObjectName("monitor")
        self.monitor_dock.setWidget(self.monitor)
        self.addDockWidget(Qt.DockWidgetArea.RightDockWidgetArea, self.monitor_dock)
        self.resizeDocks([self.board_dock], [420], Qt.Orientation.Horizontal)

        # Actions
        def act(text, slot, shortcut=None, ico=None):
            a = QAction(text, self)
            if shortcut:
                a.setShortcut(QKeySequence(shortcut))
            if ico:
                a.setIcon(icon(ico))
            a.triggered.connect(slot)
            return a

        self.a_new_project = act("New Project…", self.new_project, "Ctrl+Shift+N")
        self.a_open_project = act("Open Project…", self.choose_project, "Ctrl+Shift+O", "SP_DirOpenIcon")
        self.a_new_file = act("New File…", self.new_file, QKeySequence.StandardKey.New)
        self.a_save = act("Save", self.save_current, QKeySequence.StandardKey.Save, "SP_DialogSaveButton")
        self.a_save_all = act("Save All", self.save_all, "Ctrl+Alt+S")
        self.a_close = act("Close Tab", lambda: self.close_tab(self.tabs.currentIndex()),
                           QKeySequence.StandardKey.Close)
        self.a_goto = act("Go to Line…", self.goto_line, "Ctrl+L")
        self.a_quit = act("Quit", self.close, QKeySequence.StandardKey.Quit)

        self.a_build = act("Build", lambda: self.build(), "Ctrl+B", "SP_MediaPlay")
        self.a_clean = act("Clean", lambda: self.build("clean"), "Ctrl+Shift+K", "SP_TrashIcon")
        self.a_stop = act("Stop", self.stop, "Ctrl+.", "SP_MediaStop")
        self.a_reload_tc = act("Reload Toolchain Environment", self.reload_toolchain)

        self.a_program = act("Program FPGA", self.program, "Ctrl+R", "SP_ArrowUp")
        self.a_scan = act("Scan JTAG Chain", self.scan, None, "SP_BrowserReload")

        self.a_simulate = act("Simulate", self.simulate, "Ctrl+Shift+R", "SP_MediaSeekForward")
        self.a_sim_pause = act("Pause / Resume", lambda: self.sim_panel.toggle_pause(), "Ctrl+Shift+P")
        self.a_sim_restart = act("Restart", lambda: self.sim_panel.restart())
        self.a_sim_stop = act("Stop Simulation", lambda: self.sim_panel.stop(), "Ctrl+Shift+.")
        self.a_sim_record = act("Record Waveform / Stop Recording", lambda: self.sim_panel.toggle_record(),
                                "Ctrl+Shift+W")
        self.a_open_wave = act("Open Waveform…", self.choose_waveform)

        self.a_check = act("Check My Work", lambda: self.lesson_panel.request_check(), "Ctrl+Shift+C",
                           "SP_DialogApplyButton")
        self.a_hint = act("Next Hint", lambda: self.lesson_panel.show_next_hint(), "Ctrl+Shift+H")
        self.a_solution = act("Show Solution…", lambda: self.lesson_panel.show_solution())
        self.a_start_over = act("Start This Lesson Over…", lambda: self.lesson_panel.start_over())
        self.programmer_group = QActionGroup(self)
        current = self.settings.value("programmer", "jtagprog")
        self.programmer_actions = {}
        for name in tools.PROGRAMMERS:
            label = "Use my programmer (jtagprog)" if name == "jtagprog" else "Use openFPGALoader"
            a = QAction(label, self, checkable=True)
            a.setChecked(name == current)
            a.triggered.connect(lambda _=False, n=name: self.settings.setValue("programmer", n))
            self.programmer_group.addAction(a)
            self.programmer_actions[name] = a

        m = self.menuBar().addMenu("&File")
        for a in (self.a_new_project, self.a_open_project, None, self.a_new_file, self.a_save,
                  self.a_save_all, self.a_close, None, self.a_quit):
            m.addSeparator() if a is None else m.addAction(a)
        m = self.menuBar().addMenu("&Edit")
        m.addAction(self.a_goto)
        m = self.menuBar().addMenu("&Build")
        for a in (self.a_build, self.a_clean, self.a_stop, None, self.a_reload_tc):
            m.addSeparator() if a is None else m.addAction(a)
        m = self.menuBar().addMenu("&Device")
        m.addAction(self.a_program)
        m.addAction(self.a_scan)
        m.addSeparator()
        for a in self.programmer_actions.values():
            m.addAction(a)
        m = self.menuBar().addMenu("&Simulate")
        for a in (self.a_simulate, self.a_sim_pause, self.a_sim_restart, self.a_sim_stop, None,
                  self.a_sim_record, self.a_open_wave, None,
                  self.board_dock.toggleViewAction(), self.monitor_dock.toggleViewAction()):
            m.addSeparator() if a is None else m.addAction(a)
        m = self.menuBar().addMenu("&Lessons")
        show = self.lessons_dock.toggleViewAction()
        show.setText("Show Lessons")
        for a in (show, None, self.a_check, self.a_hint, self.a_solution, None, self.a_start_over):
            m.addSeparator() if a is None else m.addAction(a)

        tb = self.addToolBar("Main")
        tb.setObjectName("main")
        tb.setToolButtonStyle(Qt.ToolButtonStyle.ToolButtonTextBesideIcon)
        for a in (self.a_open_project, self.a_save, None, self.a_build, self.a_program,
                  self.a_scan, self.a_simulate, self.a_stop, None, self.a_check):
            tb.addSeparator() if a is None else tb.addAction(a)

        self.status_tc = QLabel("toolchain: not loaded")
        self.statusBar().addPermanentWidget(self.status_tc)

    def _update_actions(self):
        busy = self.runner.busy() or self.env_capture.proc is not None
        has_project = self.project_dir is not None
        for a in (self.a_build, self.a_clean, self.a_program, self.a_simulate):
            a.setEnabled(has_project and not busy)
        sim_on = self.sim_panel.running()
        for a in (self.a_sim_pause, self.a_sim_stop, self.a_sim_record):
            a.setEnabled(sim_on)
        self.a_sim_restart.setEnabled(self.sim_panel.b_restart.isEnabled())
        self.a_scan.setEnabled(not busy)
        self.a_check.setEnabled(not busy and self.lesson_panel.current() is not None)
        self.a_stop.setEnabled(busy)
        self.a_new_file.setEnabled(has_project)
        ed = self.current_editor()
        self.a_save.setEnabled(ed is not None)
        self.a_goto.setEnabled(ed is not None)
        self.a_close.setEnabled(ed is not None)

    # ---- projects and files ------------------------------------------------

    def open_project(self, path: Path):
        path = Path(path).resolve()
        if not self.close_all_tabs():
            return
        self.project_dir = path
        self.settings.setValue("project", str(path))
        self.fs.setRootPath(str(path))
        self.tree.setRootIndex(self.fs.index(str(path)))
        self.setWindowTitle(f"{path.name} — FPGA Workbench")
        name = tools.project_name(path)
        for candidate in (path / f"{name}.v", path / f"{name}.sv"):
            if candidate.exists():
                self.open_file(candidate)
                break
        self.lesson_panel.select_for_project(path)
        self._update_actions()

    def _project_lesson(self):
        """The lesson whose my-lessons/ folder is the open project, or None."""
        return self.lesson_panel.select_for_project(self.project_dir) if self.project_dir else None

    def open_lesson_project(self, path, files):
        if self.project_dir is None or Path(path).resolve() != self.project_dir:
            self.open_project(path)
        if self.project_dir == Path(path).resolve():   # (the user may have cancelled)
            for f in files:
                self.open_file(f)

    def open_solution(self, path):
        """A lesson's reference solution, read-only, in its own tab."""
        ed = self.open_file(path)
        if isinstance(ed, CodeEditor):
            ed.setReadOnly(True)
            i = self.tabs.indexOf(ed)
            self.tabs.setTabText(i, f"{Path(path).name} (solution)")
            self.tabs.setTabToolTip(i, f"Reference solution, read-only: {path}")

    def choose_project(self):
        start = str(self.project_dir.parent if self.project_dir else tools.HDL)
        d = QFileDialog.getExistingDirectory(self, "Open Project Folder", start)
        if d:
            self.open_project(Path(d))

    def new_project(self):
        name, ok = QInputDialog.getText(self, "New Project",
                                        "Project name (also the top module's name):")
        if not ok or not name:
            return
        parent = QFileDialog.getExistingDirectory(self, "Create the project inside…", str(tools.HDL))
        if not parent:
            return
        try:
            dest = tools.new_project_from_template(Path(parent) / name, name)
        except (ValueError, OSError) as e:
            QMessageBox.warning(self, "New Project", str(e))
            return
        self.open_project(dest)

    def new_file(self):
        name, ok = QInputDialog.getText(self, "New File", "File name (e.g. uart_tx.v):")
        if not ok or not name:
            return
        path = self.project_dir / name
        if path.exists():
            QMessageBox.warning(self, "New File", f"{name} already exists.")
            return
        if path.suffix == ".v":
            path.write_text(f"`default_nettype none\n\nmodule {path.stem} (\n);\n\nendmodule\n")
        else:
            path.write_text("")
        self.open_file(path)

    def _tree_activated(self, index):
        path = Path(self.fs.filePath(index))
        if path.is_file():
            if tools.is_text_file(path) or path.suffix == ".vcd":
                self.open_file(path)
            elif path.suffix == ".bit":
                self.program(path)

    def editors(self):
        return [self.tabs.widget(i) for i in range(self.tabs.count())]

    def current_editor(self):
        w = self.tabs.currentWidget()
        return w if isinstance(w, CodeEditor) else None

    def open_file(self, path: Path):
        path = Path(path).resolve()
        for i, ed in enumerate(self.editors()):
            if ed.path == path:
                self.tabs.setCurrentIndex(i)
                return ed
        try:
            if path.suffix == ".vcd":          # a waveform: open the viewer instead
                self.save_all()
                ed = WaveView(path)
            else:
                ed = CodeEditor(path)
        except (OSError, ValueError) as e:
            QMessageBox.warning(self, "Open File", str(e))
            return None
        if isinstance(ed, CodeEditor):
            ed.dirty_changed.connect(lambda dirty, e=ed: self._set_tab_title(e))
        i = self.tabs.addTab(ed, path.name)
        self.tabs.setTabToolTip(i, str(path))
        self.tabs.setCurrentIndex(i)
        self._update_actions()
        return ed

    def _set_tab_title(self, ed):
        i = self.tabs.indexOf(ed)
        if i >= 0:
            self.tabs.setTabText(i, ed.path.name + (" •" if ed.is_dirty() else ""))

    def open_location(self, file, line):
        path = Path(file)
        if not path.is_absolute() and self.project_dir:
            path = self.project_dir / file
            if not path.exists():
                matches = list(self.project_dir.rglob(Path(file).name))
                path = matches[0] if matches else path
        if path.exists():
            ed = self.open_file(path)
            if ed and line:
                ed.goto_line(line)

    def save_current(self):
        ed = self.current_editor()
        if ed:
            ed.save()

    def save_all(self):
        for ed in self.editors():
            if ed.is_dirty():
                ed.save()

    def goto_line(self):
        ed = self.current_editor()
        if not ed:
            return
        n, ok = QInputDialog.getInt(self, "Go to Line", "Line:", ed.textCursor().blockNumber() + 1,
                                    1, ed.blockCount())
        if ok:
            ed.goto_line(n)

    def _confirm_discard(self, ed):
        if not ed.is_dirty():
            return True
        r = QMessageBox.question(
            self, "Unsaved changes", f"Save changes to {ed.path.name}?",
            QMessageBox.StandardButton.Save | QMessageBox.StandardButton.Discard
            | QMessageBox.StandardButton.Cancel)
        if r == QMessageBox.StandardButton.Save:
            ed.save()
        return r != QMessageBox.StandardButton.Cancel

    def close_tab(self, index):
        ed = self.tabs.widget(index)
        if ed is None or not self._confirm_discard(ed):
            return False
        self.tabs.removeTab(index)
        ed.deleteLater()
        self._update_actions()
        return True

    def close_all_tabs(self):
        while self.tabs.count():
            if not self.close_tab(0):
                return False
        return True

    def closeEvent(self, event):
        if not self.close_all_tabs():
            event.ignore()
            return
        self.runner.stop()
        self.sim_panel.stop()
        self.settings.setValue("geometry", self.saveGeometry())
        event.accept()

    # ---- running tools -------------------------------------------------------
    #
    # A "step" is (title, argv, needs_toolchain_env, on_success).  Steps run one
    # after another; Program, for instance, is "make" then "program.py".

    def _run(self, *steps):
        self.problems.clear()
        self.bottom.setCurrentWidget(self.log)
        self._pending = list(steps)
        self._next_step()

    def _next_step(self):
        if not self._pending:
            self._update_actions()
            return
        title, argv, needs_env = self._pending[0][:3]
        cwd = self._pending[0][4] if len(self._pending[0]) > 4 else (self.project_dir or tools.REPO)
        if needs_env and self.toolchain_env is None:
            self._load_toolchain()
            return
        env = self.toolchain_env if needs_env else dict(os.environ)
        if needs_env and not tools.which(argv[0], env):
            self.log.append_line(f"error: {argv[0]} is not in the toolchain shell. If you just "
                                 "updated the repository, use Build ▸ Reload Toolchain Environment.",
                                 ERROR_COLOR)
            self._steps_failed()
            return
        self.log.append_line(f"▶ {title}:  {' '.join(argv)}", INFO_COLOR, bold=True)
        self.runner.start(argv, cwd, env)
        self._update_actions()

    def _on_tool_line(self, line):
        if self._checking is not None:
            self._check_lines.append(line)
            if line.startswith("FAIL "):
                self.log.append_line(line, ERROR_COLOR)
                return
        p = tools.parse_problem(line)
        color = None
        if p:
            color = ERROR_COLOR if p.severity == "error" else WARN_COLOR
            item = QListWidgetItem(("✖ " if p.severity == "error" else "⚠ ") + p.message)
            item.setData(Qt.ItemDataRole.UserRole, (p.file, p.line))
            item.setForeground(color)
            self.problems.addItem(item)
        self.log.append_line(line, color)

    def _on_tool_finished(self, code):
        step = self._pending.pop(0)
        title, on_success = step[0], step[3]
        if code == 0:
            self.log.append_line(f"✔ {title} finished", INFO_COLOR, bold=True)
            if on_success:
                on_success()
            self._next_step()
        else:
            self.log.append_line(f"✖ {title} failed (exit code {code})", ERROR_COLOR, bold=True)
            self._steps_failed()
        errors = sum(1 for i in range(self.problems.count())
                     if self.problems.item(i).text().startswith("✖"))
        self.bottom.setTabText(1, f"Problems ({errors})" if errors else "Problems")

    def _problem_activated(self, item):
        file, line = item.data(Qt.ItemDataRole.UserRole)
        if file:
            self.open_location(file, line)

    def _steps_failed(self):
        """A step failed (or couldn't start): drop the ones queued behind it."""
        self._pending = []
        if self._checking is not None:
            self._finish_check()
        self._update_actions()

    def stop(self):
        self._pending = self._pending[:1]   # finish handler pops the current one
        self.runner.stop()
        if self.env_capture.proc is not None:
            self.env_capture.proc.kill()

    # ---- toolchain environment ---------------------------------------------

    def _load_toolchain(self):
        if tools.already_in_toolchain():
            self._on_env_ready(dict(os.environ), "")
            return
        self.log.append_line("Loading the openXC7 toolchain shell (nix develop). "
                             "The very first time this builds the toolchain and can take a long while…",
                             INFO_COLOR)
        self.status_tc.setText("toolchain: loading…")
        self.env_capture.start(tools.toolchain_env_command(), tools.REPO, dict(os.environ),
                               tools.parse_env0)
        self._update_actions()

    def _on_env_ready(self, env, err):
        if env is None:
            self.status_tc.setText("toolchain: failed")
            self.log.append_line("error: could not enter the toolchain shell:", ERROR_COLOR)
            for ln in err.strip().splitlines()[-15:]:
                self.log.append_line("  " + ln, ERROR_COLOR)
            self.log.append_line("See README.md, section 'Install the FPGA toolchain'.", ERROR_COLOR)
            self._steps_failed()
            return
        else:
            self.toolchain_env = env
            self.status_tc.setText("toolchain: ready")
        self._next_step()

    def reload_toolchain(self):
        self.toolchain_env = None
        self.status_tc.setText("toolchain: not loaded")

    # ---- the three big buttons ---------------------------------------------

    def build(self, target=None):
        self.save_all()
        title = f"make {target}" if target else "Build"
        self._run((title, tools.make_command(target), True, None))

    def program(self, bitfile=None):
        programmer = "openFPGALoader" if self.programmer_actions["openFPGALoader"].isChecked() else "jtagprog"

        def program_step():
            bit = Path(bitfile) if bitfile else tools.find_bitfile(self.project_dir)
            if bit is None:
                self.log.append_line("error: no .bit file found after the build", ERROR_COLOR)
                return
            argv, needs_env = tools.program_command(bit, programmer)
            # Inserted right after the current step, which is about to be popped.
            self._pending.insert(1, (f"Program ({programmer})", argv, needs_env, None))

        if bitfile:                      # a .bit picked in the tree: no build
            argv, needs_env = tools.program_command(Path(bitfile), programmer)
            self._run((f"Program ({programmer})", argv, needs_env, None))
        else:                            # build (if anything changed), then program
            self.save_all()
            self._run(("Build", tools.make_command(), True, program_step))

    def scan(self):
        self._run(("Scan JTAG chain", tools.scan_command(), False, None))

    # ---- the simulator -------------------------------------------------------
    #
    # Simulate = write the wrapper (boardsim/build.py), compile the design
    # with Verilator (from the repository's `sim` Nix shell, see tools.sim_command), then start the program it
    # made in the Board panel. See boardsim/README.md.

    def simulate(self):
        self.save_all()
        self.sim_panel.stop()
        project = simbuild.load_project(self.project_dir)
        if not project.sources:
            self.log.append_line("error: no Verilog files in this project", ERROR_COLOR)
            return
        wrapper = simbuild.write_wrapper(project)
        self.board_dock.show()
        self.monitor_dock.show()
        self.board_dock.raise_()

        def start():
            self.sim_panel.start(project.exe, project.dir,
                                 uses_hdmi=any(k.startswith("HDMI OUT clock") for k in wrapper.used))
            if wrapper.used:
                self.log.append_line("On the simulated board: " + ", ".join(
                    f"{label} = {port}" for label, port in wrapper.used.items()), INFO_COLOR)

        self._run(("Build simulator (Verilator)", tools.sim_command(simbuild.verilator_command(project)),
                   False, start))
        # _run clears the problem list, so add the wrapper's warnings after it.
        for w in wrapper.warnings:
            self._on_tool_line("Warning: " + w)

    def _on_sim_line(self, line):
        """Output from the running simulator ($display, warnings)."""
        self._on_tool_line(line)

    def choose_waveform(self):
        start = str(self.project_dir or tools.HDL)
        f, _ = QFileDialog.getOpenFileName(self, "Open Waveform", start, "Waveforms (*.vcd)")
        if f:
            self.open_file(Path(f))

    # ---- lessons -----------------------------------------------------------------
    #
    # Check = compile the lesson's checker (lessons/NN-name/check/tb.sv) with
    # your files using Verilator, inside the toolchain shell, then run it in
    # your lesson folder and read what it prints (lessons/check.py).

    def check_lesson(self, lesson):
        if self.runner.busy() or self.env_capture.proc is not None:
            return
        work = lesson.work_dir(self.lesson_panel.work)
        self.save_all()
        self._checking = lesson
        self._check_lines = []
        self.lesson_panel.check_started()
        missing = lesson_check.missing_sources(lesson, work)
        if missing:
            self._check_lines = ["RESULT FAIL missing file(s) in my-lessons/" + lesson.id + ": "
                                 + ", ".join(missing)]
            self._finish_check()
            return
        lesson_check.prepare(work)
        self._run(("Compile checker (Verilator)", tools.sim_command(lesson_check.compile_command(lesson, work)),
                   False, None, work),
                  (f"Check lesson {lesson.number}", lesson_check.run_command(work), False,
                   self._finish_check, work))

    def _finish_check(self):
        lesson, self._checking = self._checking, None
        result = lesson_check.parse(self._check_lines)
        if not result.finished and not any(ln.startswith("TEST ") for ln in self._check_lines):
            result.summary = "your design didn't compile; see the Problems tab"
        self.lesson_panel.show_result(lesson, result)
        if result.passed:
            self.log.append_line(f"✔ Lesson {lesson.number} passed: {result.summary}", INFO_COLOR, bold=True)
        self._update_actions()
