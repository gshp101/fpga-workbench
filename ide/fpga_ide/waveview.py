"""A small waveform viewer for the .vcd files the simulator records.

Left: every signal in the recording, grouped by module instance; tick the
ones to show. Right: their waveforms over time.

    mouse wheel           scroll in time        ⌘/Ctrl + wheel   zoom around the mouse
    click                 put the cursor there (values at the cursor show on the left)
    Fit                   whole recording       + / -            zoom in / out

One-bit signals are drawn as high/low lines, buses as boxes with their value
in hex. Where there are more changes than pixels (a fast clock seen from far
away), the trace becomes a solid band: zoom in to see the edges.
"""

import bisect
import math
from pathlib import Path

from PySide6.QtCore import QPointF, QRectF, Qt, Signal
from PySide6.QtGui import QColor, QFont, QFontDatabase, QPainter, QPen
from PySide6.QtWidgets import (
    QHBoxLayout, QLabel, QScrollBar, QSplitter, QToolButton, QTreeWidget, QTreeWidgetItem,
    QVBoxLayout, QWidget,
)

from . import tools  # noqa: F401  (also puts boardsim/ on the import path)

from boardsim import vcd
from boardsim.protocol import format_time

ROW_H = 30
WAVE_COLOR = QColor("#3ddc84")
BUS_COLOR = QColor("#5aa9ff")
X_COLOR = QColor("#e5484d")
CURSOR_COLOR = QColor("#ffb347")


def ruler_label(t, step):
    """A time with just enough digits to tell ticks `step` apart, in the
    unit that suits the time itself: 80.13002 ms, not 80.13 ms five times."""
    for unit, scale in (("s", 1e12), ("ms", 1e9), ("us", 1e6), ("ns", 1e3), ("ps", 1)):
        if t >= scale or unit == "ps":
            break
    digits = max(0, math.ceil(math.log10(scale / step) - 1e-9)) if step < scale else 0
    return f"{t / scale:.{digits}f} {unit}"


class WaveCanvas(QWidget):
    cursor_moved = Signal(int)        # time in ps
    view_changed = Signal()

    def __init__(self, waves: vcd.Waves):
        super().__init__()
        self.waves = waves
        self.rows = []                # vcd.Signal shown, top to bottom
        self.t0 = 0                   # time at the left edge, ps
        self.ps_per_px = 1.0
        self.cursor = None
        self.setMinimumWidth(300)
        self.setFont(QFontDatabase.systemFont(QFontDatabase.SystemFont.FixedFont))
        self.fit()

    def resizeEvent(self, e):
        super().resizeEvent(e)
        if not getattr(self, "_fitted", False) and self.width() > 150:
            self._fitted = True       # first real size: show the whole recording
            self.fit()

    # -- view --
    def fit(self):
        w = self.waves
        self.t0 = w.start_time
        self.ps_per_px = max(w.end_time - w.start_time, 1000) / max(self.width() - 20, 100)
        self.update()
        self.view_changed.emit()

    def zoom(self, factor, at_x=None):
        if at_x is None:
            at_x = self.width() / 2
        t_at = self.t0 + at_x * self.ps_per_px
        self.ps_per_px = max(0.01, self.ps_per_px / factor)
        self.t0 = max(0, t_at - at_x * self.ps_per_px)
        self.update()
        self.view_changed.emit()

    def scroll_to(self, t0):
        self.t0 = max(0, t0)
        self.update()
        self.view_changed.emit()

    def x_of(self, t):
        return (t - self.t0) / self.ps_per_px

    def wheelEvent(self, e):
        d = e.angleDelta()
        if e.modifiers() & (Qt.KeyboardModifier.ControlModifier | Qt.KeyboardModifier.MetaModifier):
            self.zoom(1.25 if d.y() > 0 else 0.8, e.position().x())
        else:
            step = d.x() if abs(d.x()) > abs(d.y()) else -d.y()
            self.scroll_to(self.t0 + step * self.ps_per_px)

    def mousePressEvent(self, e):
        self.cursor = int(self.t0 + e.position().x() * self.ps_per_px)
        self.cursor_moved.emit(self.cursor)
        self.update()

    def mouseMoveEvent(self, e):
        if e.buttons():
            self.mousePressEvent(e)

    # -- drawing --
    def paintEvent(self, _):
        p = QPainter(self)
        p.fillRect(self.rect(), QColor("#16181b"))
        w = self.width()
        t1 = self.t0 + w * self.ps_per_px

        # Time ruler on top
        p.setPen(QColor("#888"))
        step = self._tick_step()
        t = (int(self.t0 // step) + 1) * step
        while t < t1:
            x = self.x_of(t)
            p.drawLine(QPointF(x, 0), QPointF(x, 6))
            p.drawText(QPointF(x + 3, 14), ruler_label(t, step))
            p.setPen(QColor("#26292d"))
            p.drawLine(QPointF(x, ROW_H), QPointF(x, self.height()))
            p.setPen(QColor("#888"))
            t += step

        for row, sig in enumerate(self.rows):
            top = ROW_H * (row + 1) + 4
            self._draw_signal(p, sig, top, top + ROW_H - 8, t1)

        # Each row's name (and its value at the cursor) in the top-left corner
        small = QFont(self.font())
        small.setPointSizeF(max(7.0, small.pointSizeF() - 2))
        p.setFont(small)
        for row, sig in enumerate(self.rows):
            label = sig.name
            if self.cursor is not None:
                label += " = " + vcd.format_value(self.waves.value_at(sig.code, self.cursor), sig.width)
            r = p.fontMetrics().boundingRect(label).adjusted(-3, -1, 3, 1)
            r.moveTo(2, ROW_H * (row + 1) - 4)
            p.fillRect(r, QColor(22, 24, 27, 210))
            p.setPen(QColor("#c9ced6"))
            p.drawText(r, Qt.AlignmentFlag.AlignCenter, label)

        if self.cursor is not None:
            x = self.x_of(self.cursor)
            p.setPen(QPen(CURSOR_COLOR, 1))
            p.drawLine(QPointF(x, 0), QPointF(x, self.height()))
        p.end()

    def _tick_step(self):
        target = 110 * self.ps_per_px          # a label every ~110 px
        step = 1
        while step * 10 <= target:
            step *= 10
        for m in (1, 2, 5, 10):
            if step * m >= target:
                return step * m
        return step * 10

    def _draw_signal(self, p, sig, y_top, y_bot, t1):
        times = self.waves.times.get(sig.code, [])
        values = self.waves.values.get(sig.code, [])
        if not times:
            return
        i = max(0, bisect.bisect_right(times, self.t0) - 1)
        end = bisect.bisect_right(times, t1) + 1
        w = self.width()
        bus = sig.width > 1
        y_mid = (y_top + y_bot) / 2
        last_x = -1e9
        dense_from = None
        for k in range(i, min(end, len(times))):
            x0 = max(-1, self.x_of(times[k]))
            x1 = min(w + 1, self.x_of(times[k + 1]) if k + 1 < len(times) else self.x_of(self.waves.end_time))
            if x1 < 0:
                continue
            if x1 - x0 < 2:                  # too many changes to draw: a solid band
                if dense_from is None:
                    dense_from = x0
                last_x = x1
                continue
            if dense_from is not None:
                p.fillRect(QRectF(dense_from, y_top, last_x - dense_from, y_bot - y_top),
                           BUS_COLOR if bus else WAVE_COLOR)
                dense_from = None
            v = values[k]
            unknown = any(c in "xz" for c in v)
            if bus:
                p.setPen(QPen(X_COLOR if unknown else BUS_COLOR, 1))
                d = min(3, (x1 - x0) / 2)
                pts = [QPointF(x0, y_mid), QPointF(x0 + d, y_top), QPointF(x1 - d, y_top),
                       QPointF(x1, y_mid), QPointF(x1 - d, y_bot), QPointF(x0 + d, y_bot), QPointF(x0, y_mid)]
                p.drawPolyline(pts)
                text = vcd.format_value(v, sig.width)
                if p.fontMetrics().horizontalAdvance(text) < x1 - x0 - 8:
                    p.drawText(QRectF(max(x0, 0) + 4, y_top, min(x1, w) - max(x0, 0) - 8, y_bot - y_top),
                               Qt.AlignmentFlag.AlignVCenter | Qt.AlignmentFlag.AlignLeft, text)
            else:
                y = y_mid if unknown else (y_top if v == "1" else y_bot)
                p.setPen(QPen(X_COLOR if unknown else WAVE_COLOR, 1.4))
                if k > i and last_x > -1e8:
                    p.drawLine(QPointF(x0, y_top), QPointF(x0, y_bot))
                p.drawLine(QPointF(x0, y), QPointF(x1, y))
            last_x = x1
        if dense_from is not None:
            p.fillRect(QRectF(dense_from, y_top, last_x - dense_from, y_bot - y_top),
                       BUS_COLOR if bus else WAVE_COLOR)


class WaveView(QWidget):
    """A whole tab: signal tree + canvas. Opened by MainWindow for .vcd files."""

    def __init__(self, path: Path):
        super().__init__()
        self.path = Path(path).resolve()
        self.waves = vcd.load(self.path)

        self.tree = QTreeWidget()
        self.tree.setHeaderLabels(["Signal", "Value"])
        self.tree.setColumnWidth(0, 190)
        self.tree.itemChanged.connect(self._ticked)
        self.canvas = WaveCanvas(self.waves)
        self.canvas.cursor_moved.connect(self._show_values)
        self.canvas.view_changed.connect(self._sync_scrollbar)

        # Signal tree: one branch per module instance.
        self._items = {}              # Signal path -> item
        branches = {}
        self.tree.blockSignals(True)
        for sig in self.waves.signals:
            if sig.scope == "TOP":            # Verilator's copy of the wrapper's ports
                continue
            parent = branches.get(sig.scope)
            if parent is None:
                parent = QTreeWidgetItem([sig.scope.split(".")[-1]])
                parent.setToolTip(0, sig.scope)
                self.tree.addTopLevelItem(parent)
                branches[sig.scope] = parent
            label = sig.name + (f" [{sig.width - 1}:0]" if sig.width > 1 else "")
            item = QTreeWidgetItem(parent, [label, ""])
            item.setFlags(item.flags() | Qt.ItemFlag.ItemIsUserCheckable)
            item.setCheckState(0, Qt.CheckState.Unchecked)
            item.setData(0, Qt.ItemDataRole.UserRole, sig)
            self._items[sig.path] = item
        # Start with the design's own ports (the wrapper's non-board wires).
        for sig in self.waves.signals:
            if sig.scope.endswith("boardsim_top") and not sig.name.startswith("bs_"):
                self._items[sig.path].setCheckState(0, Qt.CheckState.Checked)
                self.canvas.rows.append(sig)
        for scope, item in branches.items():
            item.setExpanded(scope.endswith("boardsim_top") or scope.endswith(".dut"))
        self.tree.blockSignals(False)

        def tool(text, slot):
            b = QToolButton()
            b.setText(text)
            b.clicked.connect(slot)
            return b

        self.scroll = QScrollBar(Qt.Orientation.Horizontal)
        self.scroll.valueChanged.connect(self._scrolled)
        info = (f"{self.path.name} · {format_time(self.waves.end_time - self.waves.start_time)} "
                f"recorded, from {format_time(self.waves.start_time)}")
        if self.waves.truncated:
            info += " · file too large, showing the beginning only"
        bar = QHBoxLayout()
        bar.addWidget(tool("Fit", self.canvas.fit))
        bar.addWidget(tool("+", lambda: self.canvas.zoom(2)))
        bar.addWidget(tool("−", lambda: self.canvas.zoom(0.5)))
        bar.addWidget(QLabel(info))
        bar.addStretch(1)

        right = QWidget()
        rl = QVBoxLayout(right)
        rl.setContentsMargins(0, 0, 0, 0)
        rl.addWidget(self.canvas, 1)
        rl.addWidget(self.scroll)
        split = QSplitter()
        split.addWidget(self.tree)
        split.addWidget(right)
        split.setStretchFactor(1, 1)
        split.setSizes([280, 800])

        lay = QVBoxLayout(self)
        lay.setContentsMargins(4, 4, 4, 4)
        lay.addLayout(bar)
        lay.addWidget(split, 1)

    # CodeEditor-like interface, so the tab code can treat both alike
    def is_dirty(self):
        return False

    def _ticked(self, item, col):
        sig = item.data(0, Qt.ItemDataRole.UserRole)
        if sig is None:
            return
        rows = self.canvas.rows
        if item.checkState(0) == Qt.CheckState.Checked and sig not in rows:
            rows.append(sig)
        elif item.checkState(0) != Qt.CheckState.Checked and sig in rows:
            rows.remove(sig)
        self.canvas.update()

    def _show_values(self, t):
        for sig in self.waves.signals:
            if sig.path in self._items:
                v = self.waves.value_at(sig.code, t)
                self._items[sig.path].setText(1, vcd.format_value(v, sig.width))

    def _sync_scrollbar(self):
        c, w = self.canvas, self.waves
        visible = c.width() * c.ps_per_px
        total = max(w.end_time - w.start_time, visible)
        # QScrollBar is int-based: work in units of 1/10000 of the recording
        self.scroll.blockSignals(True)
        self.scroll.setRange(0, 10000)
        self.scroll.setPageStep(max(1, int(10000 * visible / total)))
        self.scroll.setValue(int(10000 * (c.t0 - w.start_time) / total))
        self.scroll.blockSignals(False)

    def _scrolled(self, v):
        c, w = self.canvas, self.waves
        total = max(w.end_time - w.start_time, c.width() * c.ps_per_px)
        c.scroll_to(w.start_time + total * v / 10000)

    def resizeEvent(self, e):
        super().resizeEvent(e)
        self._sync_scrollbar()
