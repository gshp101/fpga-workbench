"""The Lessons panel: pick a lesson, read it, start it, check your work,
reveal hints and, if you must, peek at the solution.

The lessons themselves (text, starter files, checkers) live in lessons/ at
the top of the repository; lessons/catalog.py knows how to find and copy
them. This file is only the widget. Checking needs the toolchain shell
(for Verilator), so the panel asks the main window to run it, the same way
the Build button does, and the window hands the result back with
show_result().
"""

from pathlib import Path

from PySide6.QtCore import Qt, Signal
from PySide6.QtWidgets import (
    QComboBox, QHBoxLayout, QLabel, QMessageBox, QPushButton, QSizePolicy, QTextBrowser,
    QToolButton, QVBoxLayout, QWidget,
)

from lessons import catalog
from lessons.check import Result

PASS_COLOR = "#2f9e44"
FAIL_COLOR = "#e5484d"
INFO_COLOR = "#3d7bd9"


def _esc(text):
    return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


class LessonPanel(QWidget):
    open_project = Signal(object, list)   # (project folder, files to open in it)
    open_solution = Signal(object)        # Path of a solution file, to show read-only
    check_requested = Signal(object)      # Lesson

    def __init__(self, work: Path = catalog.WORK, parent=None):
        super().__init__(parent)
        self.work = Path(work)
        self.lessons = catalog.all_lessons()
        self.progress = catalog.Progress(self.work)
        self._checking = False

        # Row 1: which lesson
        self.prev = QToolButton(text="◀")
        self.prev.setToolTip("Previous lesson")
        self.prev.clicked.connect(lambda: self.select(self.combo.currentIndex() - 1))
        self.next = QToolButton(text="▶")
        self.next.setToolTip("Next lesson")
        self.next.clicked.connect(lambda: self.select(self.combo.currentIndex() + 1))
        self.combo = QComboBox()
        self.combo.setSizePolicy(QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Fixed)
        self.combo.currentIndexChanged.connect(self._show_lesson)
        top = QHBoxLayout()
        top.addWidget(self.prev)
        top.addWidget(self.combo)
        top.addWidget(self.next)

        # The text
        self.text = QTextBrowser()
        self.text.setOpenExternalLinks(True)

        # Result of the last check
        self.result = QLabel()
        self.result.setWordWrap(True)
        self.result.setTextFormat(Qt.TextFormat.RichText)
        self.result.setTextInteractionFlags(Qt.TextInteractionFlag.TextSelectableByMouse)

        # Buttons
        self.b_start = QPushButton("Start Lesson")
        self.b_start.setToolTip("Copy the starting files to my-lessons/ and open them")
        self.b_start.clicked.connect(self.start_current)
        self.b_check = QPushButton("Check")
        self.b_check.setToolTip("Run the checker on your files (Lessons ▸ Check My Work)")
        self.b_check.clicked.connect(self.request_check)
        self.b_hint = QPushButton("Hint")
        self.b_hint.clicked.connect(self.show_next_hint)
        self.b_solution = QPushButton("Solution…")
        self.b_solution.setToolTip("Open the reference solution, read-only, next to your file")
        self.b_solution.clicked.connect(self.show_solution)
        row = QHBoxLayout()
        for b in (self.b_start, self.b_check, self.b_hint, self.b_solution):
            row.addWidget(b)

        lay = QVBoxLayout(self)
        lay.setContentsMargins(4, 4, 4, 4)
        lay.addLayout(top)
        lay.addWidget(self.text, 1)
        lay.addWidget(self.result)
        lay.addLayout(row)

        self._fill_combo()
        # Open on the first lesson that hasn't been passed.
        first = next((i for i, l in enumerate(self.lessons) if not self.progress.passed(l.id)), 0)
        self.select(first)

    # ---- which lesson ----------------------------------------------------------

    def current(self):
        i = self.combo.currentIndex()
        return self.lessons[i] if 0 <= i < len(self.lessons) else None

    def select(self, index):
        if 0 <= index < len(self.lessons):
            self.combo.setCurrentIndex(index)
            self._show_lesson()

    def select_for_project(self, project_dir):
        """Called when the IDE opens a project: if it's one of my-lessons/,
        show that lesson. Returns the lesson or None."""
        try:
            p = Path(project_dir).resolve()
        except OSError:
            return None
        for i, lesson in enumerate(self.lessons):
            if lesson.work_dir(self.work).resolve() == p:
                self.select(i)
                return lesson
        return None

    def _label(self, lesson):
        mark = "✔ " if self.progress.passed(lesson.id) else ""
        return f"{mark}{lesson.number}. {lesson.title}"

    def _fill_combo(self):
        i = self.combo.currentIndex()
        self.combo.blockSignals(True)
        self.combo.clear()
        for lesson in self.lessons:
            self.combo.addItem(self._label(lesson))
        self.combo.setCurrentIndex(max(i, 0))
        self.combo.blockSignals(False)

    def _show_lesson(self, *_):
        lesson = self.current()
        if lesson is None:
            return
        self.prev.setEnabled(self.combo.currentIndex() > 0)
        self.next.setEnabled(self.combo.currentIndex() < len(self.lessons) - 1)
        self._render_text()
        started = catalog.is_started(lesson, self.work)
        self.b_start.setText("Open My Project" if started else "Start Lesson")
        self.b_check.setEnabled(started and not self._checking)
        self._update_hint_button()
        if self.progress.passed(lesson.id):
            self._set_result(f"<b style='color:{PASS_COLOR}'>✔ Passed</b>"
                             + (" Try the next lesson ▶" if self.next.isEnabled() else ""))
        elif started:
            self._set_result("Your files are in <code>my-lessons/" + _esc(lesson.id) + "/</code>. "
                             "Press <b>Check</b> when you're ready.")
        else:
            self._set_result("Press <b>Start Lesson</b> to get the starting files.")

    def _render_text(self, scroll_to_end=False):
        lesson = self.current()
        md = lesson.text
        shown = min(self.progress.hints_seen(lesson.id), len(lesson.hints))
        if shown:
            md += "\n\n---\n\n## Hints\n\n"
            md += "\n\n".join(f"**Hint {n + 1}.** {h}" for n, h in enumerate(lesson.hints[:shown]))
        self.text.setMarkdown(md)
        bar = self.text.verticalScrollBar()
        bar.setValue(bar.maximum() if scroll_to_end else 0)

    def _update_hint_button(self):
        lesson = self.current()
        left = len(lesson.hints) - self.progress.hints_seen(lesson.id)
        self.b_hint.setEnabled(left > 0)
        self.b_hint.setText(f"Hint ({left} left)" if left > 0 else "No more hints")

    def _set_result(self, html):
        self.result.setText(html)

    # ---- actions -----------------------------------------------------------------

    def start_current(self):
        lesson = self.current()
        work_dir = catalog.start(lesson, self.work)
        self._show_lesson()
        self.open_project.emit(work_dir, [work_dir / name for name in lesson.edit])

    def show_next_hint(self):
        lesson = self.current()
        n = self.progress.hints_seen(lesson.id)
        if n < len(lesson.hints):
            self.progress.set_hints_seen(lesson.id, n + 1)
        self._render_text(scroll_to_end=True)
        self._update_hint_button()

    def show_solution(self):
        lesson = self.current()
        msg = "This opens the reference solution read-only, next to your file."
        if self.b_hint.isEnabled():
            msg += "\n\nStuck? A hint may be enough."
        r = QMessageBox.question(self, "Show the solution?", msg)
        if r != QMessageBox.StandardButton.Yes:
            return
        for name in lesson.edit:
            self.open_solution.emit(lesson.solution(name))

    def start_over(self):
        lesson = self.current()
        if not catalog.is_started(lesson, self.work):
            return
        r = QMessageBox.question(
            self, "Start over?",
            f"Move your my-lessons/{lesson.id} folder to my-lessons/.old/ and copy the "
            "starting files again? Nothing is deleted.")
        if r != QMessageBox.StandardButton.Yes:
            return
        catalog.reset(lesson, self.work)
        self.start_current()

    def request_check(self):
        lesson = self.current()
        if lesson is None or self._checking:
            return
        if not catalog.is_started(lesson, self.work):
            self.start_current()
        self.check_requested.emit(lesson)

    # ---- the window tells us how a check went --------------------------------------

    def check_started(self):
        self._checking = True
        self.b_check.setEnabled(False)
        self._set_result(f"<span style='color:{INFO_COLOR}'>Checking… (compiling the checker "
                         "takes a few seconds; the Output tab shows what's happening)</span>")

    def show_result(self, lesson, result: Result):
        self._checking = False
        if result.passed:
            self.progress.mark_passed(lesson.id)
            self._fill_combo()
        if self.current() is not lesson:
            self._show_lesson()
            return
        self.b_check.setEnabled(True)
        if result.passed:
            html = (f"<b style='color:{PASS_COLOR}'>✔ Passed!</b> {_esc(result.summary)}."
                    " Now try it on the simulated board (Simulate), then the real one (Program FPGA).")
        else:
            html = f"<b style='color:{FAIL_COLOR}'>✖ Not yet:</b> {_esc(result.summary)}"
            if result.failures:
                html += "<ul style='margin:2px 0 0 -20px'>" + "".join(
                    f"<li>{_esc(f)}</li>" for f in result.failures[:3]) + "</ul>"
                if len(result.failures) > 3:
                    html += "More in the Output tab."
            elif not result.finished:
                html += ". See the Output and Problems tabs."
        self._set_result(html)
