"""The simulator's side of the IDE: a virtual PYNQ-Z2 you can click on, and a
virtual HDMI monitor.

    SimProcess    runs the simulator program (built by Verilator, see
                  boardsim/) and turns its messages into Qt signals
    BoardView     draws the board: LEDs light up, buttons and switches are
                  clickable
    MonitorView   shows the pictures decoded from the HDMI OUT pins
    SimPanel      the board with Run / Pause / Stop / Record controls

How a simulation starts (MainWindow.simulate): boardsim.build writes a
wrapper and runs Verilator in the toolchain shell, then SimPanel.start()
launches the program it built.
"""

import time
from pathlib import Path

from PySide6.QtCore import QObject, QPointF, QProcess, QRectF, QSize, Qt, Signal
from PySide6.QtGui import QBrush, QColor, QFont, QImage, QPainter, QPainterPath, QPen, QRadialGradient
from PySide6.QtWidgets import (
    QCheckBox, QHBoxLayout, QLabel, QSizePolicy, QToolButton, QVBoxLayout, QWidget,
)

from . import tools  # noqa: F401  (also puts boardsim/ on the import path)

from boardsim.protocol import Frame, MessageReader, Status, Text, WaveformDone, format_time


# ---- the running simulator ---------------------------------------------------------

class SimProcess(QObject):
    """One run of the simulator program. Talks the text-commands-in /
    binary-messages-out protocol described in boardsim/harness/sim_main.cpp."""
    status = Signal(object)      # protocol.Status
    frame = Signal(object)       # protocol.Frame
    message = Signal(str)        # a line for the Output log
    waveform_done = Signal(str)  # path of a .vcd the simulator just closed
    finished = Signal(int)       # exit code

    def __init__(self, parent=None):
        super().__init__(parent)
        self.proc = None
        self.reader = MessageReader()
        self._err = ""

    def running(self):
        return self.proc is not None

    def start(self, exe: Path, cwd: Path, env: dict = None):
        assert not self.running()
        self.reader = MessageReader()
        p = QProcess(self)
        p.setWorkingDirectory(str(cwd))
        if env is not None:
            from .runner import qenv
            p.setProcessEnvironment(qenv(env))
        p.readyReadStandardOutput.connect(self._read_out)
        p.readyReadStandardError.connect(self._read_err)
        p.finished.connect(self._done)
        p.errorOccurred.connect(self._error)
        self.proc = p
        p.start(str(exe), [])

    def send(self, command: str):
        if self.proc:
            self.proc.write((command + "\n").encode())

    def stop(self):
        if not self.proc:
            return
        self.send("quit")
        if not self.proc.waitForFinished(2000):
            self.proc.kill()
            self.proc.waitForFinished(1000)

    def _read_out(self):
        for m in self.reader.feed(bytes(self.proc.readAllStandardOutput())):
            if isinstance(m, Status):
                self.status.emit(m)
            elif isinstance(m, Frame):
                self.frame.emit(m)
            elif isinstance(m, Text):
                self.message.emit(m.text)
            elif isinstance(m, WaveformDone):
                self.waveform_done.emit(m.path)

    def _read_err(self):
        text = self._err + bytes(self.proc.readAllStandardError()).decode("utf-8", "replace")
        *lines, self._err = text.split("\n")
        for ln in lines:
            self.message.emit(ln)

    def _done(self, code, status):
        if self.proc is None:
            return
        self._read_out()
        self._read_err()
        if self._err:
            self.message.emit(self._err)
            self._err = ""
        p, self.proc = self.proc, None
        p.deleteLater()
        self.finished.emit(code if status == QProcess.ExitStatus.NormalExit else -1)

    def _error(self, err):
        if err == QProcess.ProcessError.FailedToStart and self.proc is not None:
            self.message.emit(f"error: could not start the simulator {self.proc.program()}")
            p, self.proc = self.proc, None
            p.deleteLater()
            self.finished.emit(-1)


# ---- the board picture -------------------------------------------------------------

PCB = QColor("#2b3a4a")
PCB_EDGE = QColor("#1b2530")
SILK = QColor("#e8edf2")
LED_OFF = QColor("#3a4652")
LED_GREEN = QColor("#3dff6e")


class BoardView(QWidget):
    """A drawing of the PYNQ-Z2's user I/O. Everything is laid out in a
    400 x 260 "board" coordinate system and scaled to the widget.

    Mouse: hold a button down to press it (right-click latches it), click a
    switch to flip it, click HDMI OUT to plug/unplug the virtual monitor."""
    button_changed = Signal(int, bool)   # BTN number, pressed
    switch_changed = Signal(int, bool)   # SW number, on
    hpd_changed = Signal(bool)           # monitor connected

    W, H = 400.0, 260.0

    def __init__(self, parent=None):
        super().__init__(parent)
        self.leds = [0.0] * 10           # brightness, board.LED_NAMES order
        self.buttons = [False] * 4
        self.latched = [False] * 4
        self.switches = [False] * 2
        self.hpd = True
        self._mouse_btn = None
        self.setMinimumSize(300, 195)
        self.setSizePolicy(QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Preferred)
        self.setMouseTracking(True)

        # Where things are, in board coordinates. Left to right as on the
        # real board: SW1 SW0, LD5 LD4, LD3..LD0, BTN3..BTN0.
        self.switch_rects = {i: QRectF(30 + (1 - i) * 36, 176, 22, 50) for i in range(2)}
        self.rgb_centers = {i: QPointF(122 + (1 - i) * 34, 200) for i in range(2)}  # 0 = LD4
        self.led_centers = {i: QPointF(212 + (3 - i) * 50, 168) for i in range(4)}
        self.button_centers = {i: QPointF(212 + (3 - i) * 50, 212) for i in range(4)}
        self.hdmi_out_rect = QRectF(250, 0, 64, 34)
        self.hdmi_in_rect = QRectF(326, 0, 64, 34)

    def sizeHint(self):
        return QSize(400, 260)

    def heightForWidth(self, w):
        return int(w * self.H / self.W)

    def hasHeightForWidth(self):
        return True

    # -- state from the simulator --
    def set_leds(self, levels):
        self.leds = list(levels) + [0.0] * (10 - len(levels))
        self.update()

    def reset_inputs(self):
        self.buttons = [False] * 4
        self.latched = [False] * 4
        self.update()

    # -- geometry --
    def _transform(self):
        s = min(self.width() / self.W, self.height() / self.H)
        ox = (self.width() - self.W * s) / 2
        oy = (self.height() - self.H * s) / 2
        return s, ox, oy

    def _to_board(self, pos):
        s, ox, oy = self._transform()
        return QPointF((pos.x() - ox) / s, (pos.y() - oy) / s)

    def _hit(self, p):
        for i, c in self.button_centers.items():
            if (p - c).manhattanLength() < 22:
                return ("btn", i)
        for i, r in self.switch_rects.items():
            if r.adjusted(-6, -6, 6, 6).contains(p):
                return ("sw", i)
        if self.hdmi_out_rect.adjusted(0, 0, 0, 14).contains(p):
            return ("hpd", 0)
        return None

    # -- mouse --
    def mousePressEvent(self, e):
        hit = self._hit(self._to_board(e.position()))
        if not hit:
            return
        kind, i = hit
        if kind == "btn":
            if e.button() == Qt.MouseButton.RightButton:     # latch / unlatch
                self.latched[i] = not self.latched[i]
                self._set_button(i, self.latched[i])
            else:
                self._mouse_btn = i
                self._set_button(i, True)
        elif kind == "sw":
            self.switches[i] = not self.switches[i]
            self.switch_changed.emit(i, self.switches[i])
        elif kind == "hpd":
            self.hpd = not self.hpd
            self.hpd_changed.emit(self.hpd)
        self.update()

    def mouseReleaseEvent(self, e):
        if self._mouse_btn is not None:
            i, self._mouse_btn = self._mouse_btn, None
            if not self.latched[i]:
                self._set_button(i, False)
            self.update()

    def mouseMoveEvent(self, e):
        hit = self._hit(self._to_board(e.position()))
        self.setCursor(Qt.CursorShape.PointingHandCursor if hit else Qt.CursorShape.ArrowCursor)

    def _set_button(self, i, pressed):
        if self.buttons[i] != pressed:
            self.buttons[i] = pressed
            self.button_changed.emit(i, pressed)

    # -- drawing --
    def paintEvent(self, _):
        p = QPainter(self)
        p.setRenderHint(QPainter.RenderHint.Antialiasing)
        s, ox, oy = self._transform()
        p.translate(ox, oy)
        p.scale(s, s)

        # The board
        p.setPen(QPen(PCB_EDGE, 2))
        p.setBrush(PCB)
        p.drawRoundedRect(QRectF(2, 8, self.W - 4, self.H - 10), 10, 10)
        for x, y in ((14, 20), (self.W - 14, 20), (14, self.H - 14), (self.W - 14, self.H - 14)):
            p.setBrush(PCB_EDGE)
            p.drawEllipse(QPointF(x, y), 5, 5)

        font = QFont(self.font())
        font.setPointSizeF(7.5)
        p.setFont(font)

        # The Zynq
        chip = QRectF(130, 52, 92, 92)
        p.setPen(QPen(QColor("#111"), 1))
        p.setBrush(QColor("#22272c"))
        p.drawRoundedRect(chip, 4, 4)
        p.setPen(QColor("#c8ced6"))
        p.drawText(chip, Qt.AlignmentFlag.AlignCenter, "XILINX\nZYNQ\nXC7Z020")
        p.setPen(SILK)
        p.drawText(QRectF(20, 40, 100, 30), Qt.AlignmentFlag.AlignLeft, "PYNQ-Z2\nsimulated")

        # HDMI connectors along the top edge
        for rect, label, active in ((self.hdmi_out_rect, "HDMI OUT", True),
                                    (self.hdmi_in_rect, "HDMI IN", False)):
            p.setPen(QPen(QColor("#777"), 1))
            p.setBrush(QColor("#b9bec4") if active else QColor("#8c9197"))
            path = QPainterPath()
            path.moveTo(rect.left(), rect.top() + 6)
            path.lineTo(rect.right(), rect.top() + 6)
            path.lineTo(rect.right(), rect.bottom() - 8)
            path.lineTo(rect.right() - 6, rect.bottom())
            path.lineTo(rect.left() + 6, rect.bottom())
            path.lineTo(rect.left(), rect.bottom() - 8)
            path.closeSubpath()
            p.drawPath(path)
            p.setPen(SILK)
            p.drawText(QRectF(rect.left() - 10, rect.bottom() + 1, rect.width() + 20, 12),
                       Qt.AlignmentFlag.AlignCenter, label)
        p.setPen(QColor("#9be7a6") if self.hpd else QColor("#e7a29b"))
        p.drawText(QRectF(self.hdmi_out_rect.left() - 40, self.hdmi_out_rect.bottom() + 12,
                          self.hdmi_out_rect.width() + 80, 12),
                   Qt.AlignmentFlag.AlignCenter, "monitor plugged in" if self.hpd else "unplugged")

        # Green LEDs
        for i, c in self.led_centers.items():
            self._draw_led(p, c, LED_GREEN, self.leds[i], f"LD{i}")

        # RGB LEDs: mix the three colours by their brightness
        for i, c in self.rgb_centers.items():
            r, g, b = self.leds[4 + 3 * i: 7 + 3 * i]
            level = max(r, g, b)
            col = QColor.fromRgbF(min(1, r / level), min(1, g / level), min(1, b / level)) if level else LED_OFF
            self._draw_led(p, c, col, level, f"LD{4 + i}", radius=9)

        # Push buttons
        for i, c in self.button_centers.items():
            down = self.buttons[i]
            p.setPen(QPen(QColor("#111"), 1))
            p.setBrush(QColor("#d9dde2"))
            p.drawRect(QRectF(c.x() - 15, c.y() - 15, 30, 30))
            p.setBrush(QColor("#2d2d2d") if not down else QColor("#575757"))
            p.drawEllipse(c, 10 if not down else 9, 10 if not down else 9)
            if self.latched[i]:
                p.setPen(QPen(QColor("#ffb347"), 2))
                p.setBrush(Qt.BrushStyle.NoBrush)
                p.drawRect(QRectF(c.x() - 17, c.y() - 17, 34, 34))
            p.setPen(SILK)
            p.drawText(QRectF(c.x() - 25, c.y() + 17, 50, 12), Qt.AlignmentFlag.AlignCenter, f"BTN{i}")

        # Slide switches
        for i, r in self.switch_rects.items():
            p.setPen(QPen(QColor("#111"), 1))
            p.setBrush(QColor("#1d1d1d"))
            p.drawRoundedRect(r, 3, 3)
            knob = QRectF(r.left() + 3, r.top() + 3 if self.switches[i] else r.bottom() - 24, r.width() - 6, 21)
            p.setBrush(QColor("#f0f0f0"))
            p.drawRoundedRect(knob, 2, 2)
            p.setPen(SILK)
            p.drawText(QRectF(r.left() - 14, r.bottom() + 3, r.width() + 28, 12),
                       Qt.AlignmentFlag.AlignCenter, f"SW{i}")
            p.drawText(QRectF(r.left() - 14, r.top() - 14, r.width() + 28, 12),
                       Qt.AlignmentFlag.AlignCenter, "ON" if self.switches[i] else "")
        p.end()

    def _draw_led(self, p, c, colour, level, label, radius=7):
        level = max(0.0, min(1.0, level))
        if level > 0.01:                         # glow
            glow = QRadialGradient(c, radius * 3.2)
            g = QColor(colour)
            g.setAlphaF(0.55 * level)
            glow.setColorAt(0, g)
            g2 = QColor(colour)
            g2.setAlphaF(0)
            glow.setColorAt(1, g2)
            p.setPen(Qt.PenStyle.NoPen)
            p.setBrush(QBrush(glow))
            p.drawEllipse(c, radius * 3.2, radius * 3.2)
        body = QColor(
            int(LED_OFF.red() + (colour.red() - LED_OFF.red()) * level),
            int(LED_OFF.green() + (colour.green() - LED_OFF.green()) * level),
            int(LED_OFF.blue() + (colour.blue() - LED_OFF.blue()) * level))
        p.setPen(QPen(QColor("#111"), 1))
        p.setBrush(body)
        p.drawRoundedRect(QRectF(c.x() - radius, c.y() - radius * 0.7, 2 * radius, 1.4 * radius), 2, 2)
        p.setPen(SILK)
        p.drawText(QRectF(c.x() - 20, c.y() - radius - 14, 40, 12), Qt.AlignmentFlag.AlignCenter, label)


# ---- the virtual monitor -----------------------------------------------------------

class MonitorView(QWidget):
    """Shows the latest frame decoded from HDMI OUT, scaled to fit."""

    def __init__(self, parent=None):
        super().__init__(parent)
        self.image = None
        self.caption = "No signal"
        self.frames = 0
        self._recent = []             # wall times of recent frames, for fps
        self.setMinimumSize(240, 180)

    def clear(self, caption="No signal"):
        self.image = None
        self.caption = caption
        self.frames = 0
        self._recent = []
        self.update()

    def show_frame(self, f: Frame):
        # .copy() so the QImage owns its pixels (the bytes object can go away)
        self.image = QImage(f.rgb, f.width, f.height, f.width * 3, QImage.Format.Format_RGB888).copy()
        self.frames += 1
        now = time.time()
        self._recent = [t for t in self._recent if now - t < 5] + [now]
        fps = (len(self._recent) - 1) / (self._recent[-1] - self._recent[0]) if len(self._recent) > 1 else 0
        self.caption = f"{f.width} × {f.height} · frame {self.frames} · {fps:.1f} frames/s"
        self.update()

    def paintEvent(self, _):
        p = QPainter(self)
        p.fillRect(self.rect(), QColor("#101010"))
        area = self.rect().adjusted(6, 6, -6, -22)
        if self.image is not None:
            img = self.image.size().scaled(area.size(), Qt.AspectRatioMode.KeepAspectRatio)
            x = area.x() + (area.width() - img.width()) // 2
            y = area.y() + (area.height() - img.height()) // 2
            p.setRenderHint(QPainter.RenderHint.SmoothPixmapTransform, False)
            p.drawImage(QRectF(x, y, img.width(), img.height()), self.image)
        else:
            p.setPen(QColor("#888"))
            p.drawText(area, Qt.AlignmentFlag.AlignCenter, "No signal")
        p.setPen(QColor("#bbb"))
        p.drawText(self.rect().adjusted(8, 0, -8, -4),
                   Qt.AlignmentFlag.AlignBottom | Qt.AlignmentFlag.AlignLeft, self.caption)
        p.end()


# ---- the panel ---------------------------------------------------------------------

class SimPanel(QWidget):
    """Board + controls. MainWindow builds the simulator and calls start()."""
    log = Signal(str)                 # lines for the Output tab
    waveform_ready = Signal(object)   # Path of a finished .vcd recording
    state_changed = Signal()          # running / paused / stopped changed

    def __init__(self, monitor: MonitorView, parent=None):
        super().__init__(parent)
        self.monitor = monitor
        self.sim = SimProcess(self)
        self.sim.status.connect(self._on_status)
        self.sim.frame.connect(self.monitor.show_frame)
        self.sim.message.connect(self.log)
        self.sim.finished.connect(self._on_finished)
        self.sim.waveform_done.connect(self._on_waveform_done)
        self.paused = False
        self.recording = None         # Path while recording a waveform
        self._last = None             # (wall time, sim ps) of the previous status
        self._speed = None
        self._exe = self._cwd = None

        self.board = BoardView()
        self.board.button_changed.connect(lambda i, on: self.sim.send(f"btn {i} {int(on)}"))
        self.board.switch_changed.connect(lambda i, on: self.sim.send(f"sw {i} {int(on)}"))
        self.board.hpd_changed.connect(lambda on: self.sim.send(f"hpd {int(on)}"))

        def tool(text, tip, slot):
            b = QToolButton()
            b.setText(text)
            b.setToolTip(tip)
            b.clicked.connect(slot)
            return b

        self.b_pause = tool("Pause", "Pause / resume simulated time", self.toggle_pause)
        self.b_restart = tool("Restart", "Start the design again from power-up", self.restart)
        self.b_stop = tool("Stop", "Stop the simulation", self.stop)
        self.b_record = tool("Record", "Record every signal to waves.vcd; click again to stop "
                             "and open it", self.toggle_record)
        self.realtime = QCheckBox("Real-time limit")
        self.realtime.setChecked(True)
        self.realtime.setToolTip("Never run faster than the real board (only matters for small designs)")
        self.realtime.toggled.connect(lambda on: self.sim.send(f"realtime {int(on)}"))

        row = QHBoxLayout()
        for w in (self.b_pause, self.b_restart, self.b_stop, self.b_record):
            row.addWidget(w)
        row.addStretch(1)
        row.addWidget(self.realtime)

        self.status = QLabel("Not running. Press Simulate (⌘⇧R) to start.")
        self.status.setWordWrap(True)
        help_ = QLabel("Hold a button with the mouse (right-click keeps it pressed). "
                       "Click a switch to flip it, HDMI OUT to unplug the monitor.")
        help_.setWordWrap(True)
        help_.setStyleSheet("color: gray; font-size: 11px;")

        lay = QVBoxLayout(self)
        lay.setContentsMargins(6, 6, 6, 6)
        lay.addLayout(row)
        lay.addWidget(self.board, 1)
        lay.addWidget(self.status)
        lay.addWidget(help_)
        self._update_buttons()

    # -- control --
    def running(self):
        return self.sim.running()

    def start(self, exe: Path, cwd: Path, env: dict = None, uses_hdmi=True):
        self.stop()
        self._uses_hdmi = uses_hdmi
        self._exe, self._cwd, self._env = Path(exe), Path(cwd), env
        self.paused = False
        self._last = None
        self._speed = None
        self.monitor.clear("Waiting for a picture…" if uses_hdmi
                           else "No signal: this design doesn't use HDMI OUT")
        self.board.set_leds([0.0] * 10)
        self.sim.start(self._exe, self._cwd, env)
        # The simulator powers up with everything released; tell it what
        # the switches show now, and whether the monitor is plugged in.
        self.board.reset_inputs()
        for i, on in enumerate(self.board.switches):
            self.sim.send(f"sw {i} {int(on)}")
        self.sim.send(f"hpd {int(self.board.hpd)}")
        self.sim.send(f"realtime {int(self.realtime.isChecked())}")
        self.status.setText("Starting…")
        self._update_buttons()

    def restart(self):
        if self._exe is not None:
            self.start(self._exe, self._cwd, self._env, self._uses_hdmi)

    def stop(self):
        self.sim.stop()                    # closes a recording, see _on_waveform_done

    def toggle_pause(self):
        if not self.running():
            return
        self.paused = not self.paused
        self.sim.send("pause" if self.paused else "run")
        self._update_buttons()

    def toggle_record(self):
        if not self.running():
            return
        if self.recording is None:
            self.recording = self._cwd / "waves.vcd"
            self.sim.send(f"trace {self.recording}")
        else:
            self.sim.send("trace off")     # answered by a WaveformDone message
        self._update_buttons()

    def _on_waveform_done(self, path):
        self.recording = None
        self._update_buttons()
        self.waveform_ready.emit(Path(path))

    def _update_buttons(self):
        on = self.running()
        for b in (self.b_pause, self.b_stop, self.b_record):
            b.setEnabled(on)
        self.b_restart.setEnabled(self._exe is not None)
        self.b_pause.setText("Resume" if self.paused else "Pause")
        self.b_record.setText("Stop recording" if self.recording else "Record")
        self.state_changed.emit()

    # -- from the simulator --
    def _on_status(self, st: Status):
        self.board.set_leds(st.leds)
        # Speed = simulated time / wall time, over windows of at least half a
        # second, so a burst of queued messages doesn't throw it off.
        now = time.time()
        if self._last is None or self.paused:
            self._last = (now, st.time_ps)
        elif now - self._last[0] >= 0.5:
            speed = (st.time_ps - self._last[1]) * 1e-12 / (now - self._last[0])
            self._speed = speed if self._speed is None else 0.6 * self._speed + 0.4 * speed
            self._last = (now, st.time_ps)
        state = "Paused" if self.paused else "Running"
        text = f"{state} · {format_time(st.time_ps)} simulated"
        if self._speed is not None and not self.paused:
            text += f" · {self._speed:.3g}× real time"
        if self.recording:
            text += " · recording"
        self.status.setText(text)

    def _on_finished(self, code):
        self.recording = None
        self.paused = False
        self.status.setText("Stopped." if code == 0 else f"The simulator stopped (exit code {code}).")
        self._update_buttons()
