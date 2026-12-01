"""Reading the simulator's messages (see harness/sim_main.cpp for the format).

The simulator writes binary messages to its stdout: 1 type byte, a 4-byte
little-endian length, then that many bytes. Feed whatever bytes arrive to
MessageReader.feed() and it hands back complete messages.
"""

import struct
from dataclasses import dataclass


@dataclass
class Status:
    time_ps: int
    leds: list         # brightness 0.0-1.0, in board.LED_NAMES order


@dataclass
class Frame:
    width: int
    height: int
    time_ps: int
    rgb: bytes         # width * height * 3 bytes, rows top to bottom


@dataclass
class Text:
    text: str


@dataclass
class WaveformDone:
    path: str          # the .vcd file, now closed


class MessageReader:
    def __init__(self):
        self.buf = bytearray()

    def feed(self, data: bytes):
        self.buf += data
        out = []
        while len(self.buf) >= 5:
            kind = chr(self.buf[0])
            (n,) = struct.unpack_from("<I", self.buf, 1)
            if len(self.buf) < 5 + n:
                break
            body = bytes(self.buf[5:5 + n])
            del self.buf[:5 + n]
            out.append(self._parse(kind, body))
        return [m for m in out if m is not None]

    @staticmethod
    def _parse(kind, body):
        if kind == "S":
            t, count = struct.unpack_from("<QB", body)
            return Status(t, [b / 255 for b in body[9:9 + count]])
        if kind == "F":
            w, h, t = struct.unpack_from("<HHQ", body)
            return Frame(w, h, t, body[12:])
        if kind == "M":
            return Text(body.decode("utf-8", "replace"))
        if kind == "W":
            return WaveformDone(body.decode("utf-8", "replace"))
        return None


def format_time(ps: int):
    """Simulated time for people: 1.234 s, 56.7 ms, 890 us, 12 ns."""
    s = ps * 1e-12
    for unit, scale in (("s", 1), ("ms", 1e-3), ("us", 1e-6), ("ns", 1e-9)):
        if s >= scale or unit == "ns":
            return f"{s / scale:.4g} {unit}"
