"""Simulate a project from the command line, without the IDE.

    python -m boardsim hdl/blinky-pynq-z2 --ms 200
    python -m boardsim hdl/hdmi-colorbars-pynq-z2 --frames 1 --png bars.png
    python -m boardsim my-project --sw 0=1 --btn 2=1 --ms 5 --vcd waves.vcd

Run it where verilator is on PATH (inside `nix develop` or `nix develop .#sim`
at the repository root).
It builds the simulator, runs it as fast as it can (no real-time limit) and
prints the LEDs; with --png it saves the last HDMI frame.
"""

import argparse
import struct
import subprocess
import sys
import time
import zlib
from pathlib import Path

from . import board, build
from .protocol import Frame, MessageReader, Status, Text, format_time


def write_png(path, width, height, rgb: bytes):
    """A minimal PNG writer (no dependencies): 8-bit RGB, no filtering."""
    def chunk(kind, data):
        return (struct.pack(">I", len(data)) + kind + data
                + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF))
    rows = b"".join(b"\0" + rgb[y * width * 3:(y + 1) * width * 3] for y in range(height))
    Path(path).write_bytes(
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(rows, 6))
        + chunk(b"IEND", b""))


def build_sim(project, quiet=False):
    """Write the wrapper and run Verilator. Returns True on success."""
    w = build.write_wrapper(project)
    for msg in w.warnings:
        print("warning:", msg, file=sys.stderr)
    cmd = build.verilator_command(project)
    r = subprocess.run(cmd, cwd=project.build_dir,
                       stdout=subprocess.DEVNULL if quiet else None)
    return r.returncode == 0


def run(project, ms=None, frames=None, inputs=(), vcd=None, timeout=600):
    """Run the built simulator. Yields its messages until `ms` of simulated
    time or `frames` HDMI frames have gone by."""
    p = subprocess.Popen([str(project.exe)], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                         cwd=project.dir)
    cmds = ["realtime 0"] + list(inputs) + ([f"trace {vcd}"] if vcd else [])
    p.stdin.write(("\n".join(cmds) + "\n").encode())
    p.stdin.flush()
    reader = MessageReader()
    seen_frames = 0
    deadline = time.time() + timeout
    try:
        while time.time() < deadline:
            data = p.stdout.read1(1 << 20)
            if not data:
                break
            for m in reader.feed(data):
                yield m
                if isinstance(m, Frame):
                    seen_frames += 1
                if frames is not None and seen_frames >= frames:
                    return
                if ms is not None and isinstance(m, Status) and m.time_ps >= ms * 1e9:
                    return
    finally:
        try:
            p.stdin.write(b"quit\n")
            p.stdin.close()
        except OSError:
            pass
        try:
            p.wait(10)
        except subprocess.TimeoutExpired:
            p.kill()


def main(argv=None):
    ap = argparse.ArgumentParser(prog="python -m boardsim", description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("project", type=Path)
    ap.add_argument("--ms", type=float, help="simulated milliseconds to run")
    ap.add_argument("--frames", type=int, help="stop after this many HDMI frames")
    ap.add_argument("--png", type=Path, help="save the last HDMI frame here")
    ap.add_argument("--btn", action="append", default=[], metavar="N=0|1", help="hold a button")
    ap.add_argument("--sw", action="append", default=[], metavar="N=0|1", help="set a switch")
    ap.add_argument("--vcd", type=Path, help="record a waveform")
    ap.add_argument("--no-build", action="store_true", help="reuse the last build")
    a = ap.parse_args(argv)
    if a.ms is None and a.frames is None:
        a.ms = 100

    project = build.load_project(a.project)
    if not a.no_build and not build_sim(project):
        return 1
    inputs = [f"btn {s.replace('=', ' ')}" for s in a.btn] + [f"sw {s.replace('=', ' ')}" for s in a.sw]

    last_status, last_frame, nframes = None, None, 0
    started = time.time()
    for m in run(project, a.ms, a.frames, inputs, a.vcd and a.vcd.resolve()):
        if isinstance(m, Status):
            last_status = m
        elif isinstance(m, Frame):
            last_frame, nframes = m, nframes + 1
            print(f"frame {nframes}: {m.width}x{m.height} at {format_time(m.time_ps)}")
        elif isinstance(m, Text):
            print(m.text)
    wall = time.time() - started

    if last_status:
        sim_s = last_status.time_ps * 1e-12
        print(f"simulated {format_time(last_status.time_ps)} in {wall:.1f} s "
              f"({sim_s / wall if wall else 0:.3g}x real time)")
        print("LEDs:", "  ".join(f"{n}={b:.2f}" for n, b in zip(board.LED_NAMES, last_status.leds)))
    if a.png:
        if last_frame:
            write_png(a.png, last_frame.width, last_frame.height, last_frame.rgb)
            print(f"saved {a.png}")
        else:
            print("no HDMI frame was received", file=sys.stderr)
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
