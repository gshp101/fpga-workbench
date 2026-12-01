"""The Board panel against a fake simulator (a small Python script that speaks
the same protocol as boardsim/harness/sim_main.cpp), so no Verilator needed."""
import os
import sys

from conftest import wait_until
from fpga_ide.simpanel import MonitorView, SimPanel

FAKE_SIM = r'''
import os, struct, sys
out = os.fdopen(1, "wb")
def send(kind, body):
    out.write(kind + struct.pack("<I", len(body)) + body); out.flush()
def status(t, leds):
    send(b"S", struct.pack("<QB", t, len(leds)) + bytes(leds))
# one 2x1 frame: a red and a blue pixel
send(b"F", struct.pack("<HHQ", 2, 1, 5) + bytes([255, 0, 0, 0, 0, 255]))
status(0, [0] * 10)
t = 0
for line in sys.stdin:
    cmd = line.split()
    t += 1000
    if cmd[:2] == ["btn", "0"]:          # LD0 follows BTN0
        status(t, [255 * int(cmd[2])] + [0] * 9)
    elif cmd == ["quit"]:
        break
    print("got", line.strip(), file=sys.stderr, flush=True)
'''


def make_fake_sim(tmp_path):
    exe = tmp_path / "fake_sim"
    exe.write_text(f"#!{sys.executable}\n{FAKE_SIM}")
    os.chmod(exe, 0o755)
    return exe


def test_board_talks_to_simulator(app, tmp_path):
    monitor = MonitorView()
    panel = SimPanel(monitor)
    log = []
    panel.log.connect(log.append)
    panel.start(make_fake_sim(tmp_path), tmp_path)
    wait_until(lambda: monitor.frames == 1)
    assert monitor.image.width() == 2 and monitor.image.pixelColor(1, 0).blue() == 255

    panel.board.button_changed.emit(0, True)          # what a mouse press on BTN0 sends
    wait_until(lambda: panel.board.leds[0] == 1.0)
    panel.board.button_changed.emit(0, False)
    wait_until(lambda: panel.board.leds[0] == 0.0)
    assert any("got btn 0 1" in ln for ln in log)       # the simulator's stderr reaches the log
    assert any("got hpd 1" in ln for ln in log)         # start() sends the board's input state

    panel.stop()
    assert not panel.running()
    assert panel.b_restart.isEnabled() and not panel.b_stop.isEnabled()
