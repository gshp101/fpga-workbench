"""Reading VCD ("value change dump") waveform files.

A VCD file is text. A header lists the signals, grouped in scopes (one per
module instance), each with a short id code:

    $scope module dut $end
    $var wire 4 & led [3:0] $end
    $upscope $end
    $enddefinitions $end

then the changes, in time order: "#1234" sets the time, "1&" or "b0101 &"
sets signal & to a value. We keep, for every id, the list of change times and
values, which is all a waveform viewer needs.
"""

import bisect
from dataclasses import dataclass, field

_UNITS = {"s": 1e12, "ms": 1e9, "us": 1e6, "ns": 1e3, "ps": 1, "fs": 1e-3}


@dataclass
class Signal:
    name: str          # e.g. "led"
    scope: str         # e.g. "TOP.boardsim_top.dut"
    width: int
    code: str          # the id in the file; several signals can share one

    @property
    def path(self):
        return f"{self.scope}.{self.name}"


@dataclass
class Waves:
    signals: list = field(default_factory=list)    # Signal, in file order
    times: dict = field(default_factory=dict)      # code -> [time in ps]
    values: dict = field(default_factory=dict)     # code -> [str: "0", "1", "x", or binary digits]
    start_time: int = 0                            # first time in the file, ps
    end_time: int = 0                              # last time in the file, ps
    truncated: bool = False                        # stopped early (file too big)

    def value_at(self, code, t):
        """The value of signal `code` at time t (None before its first change)."""
        ts = self.times.get(code, [])
        i = bisect.bisect_right(ts, t) - 1
        return self.values[code][i] if i >= 0 else None

    def scopes(self):
        out = []
        for s in self.signals:
            if s.scope not in out:
                out.append(s.scope)
        return out


def format_value(v, width):
    """A value as people read it: 0/1 for one bit, hex for buses."""
    if v is None:
        return ""
    if width == 1 or len(v) == 1 and v in "01":
        return v
    if any(c not in "01" for c in v):
        return v if len(v) <= 8 else "x"
    n = int(v, 2)
    return f"{n:X}" if width <= 4 else f"{n:0{(width + 3) // 4}X}"


def load(path, max_changes=5_000_000):
    """Read a VCD file. Stops (and sets truncated) after max_changes value
    changes, so a huge recording can't eat all memory."""
    w = Waves()
    scale = 1.0
    scope = []
    by_code = {}
    t = None
    changes = 0
    with open(path, "r", errors="replace") as f:
        # ---- header ----
        tokens = []
        for line in f:
            tokens += line.split()
            if "$enddefinitions" in tokens:
                break
            # Process complete "$keyword ... $end" groups.
            while "$end" in tokens:
                i = tokens.index("$end")
                group, tokens = tokens[:i], tokens[i + 1:]
                if not group:
                    continue
                kw = group[0]
                if kw == "$timescale":
                    spec = "".join(group[1:])
                    num = "".join(c for c in spec if c.isdigit()) or "1"
                    unit = spec[len(num):].strip() or "s"
                    scale = int(num) * _UNITS.get(unit, 1)
                elif kw == "$scope":
                    scope.append(group[2] if len(group) > 2 else "?")
                elif kw == "$upscope":
                    scope.pop()
                elif kw == "$var" and len(group) >= 5:
                    width, code, name = int(group[2]), group[3], group[4]
                    s = Signal(name, ".".join(scope), width, code)
                    w.signals.append(s)
                    by_code.setdefault(code, s)
                    w.times.setdefault(code, [])
                    w.values.setdefault(code, [])

        # ---- value changes ----
        times, values = w.times, w.values
        for line in f:
            line = line.strip()
            if not line:
                continue
            c = line[0]
            if c == "#":
                t = int(int(line[1:]) * scale)
                if not changes and w.start_time == 0:
                    w.start_time = t
                continue
            if c in "01xzXZ":
                code, v = line[1:], c.lower()
            elif c in "bBrR":
                v, _, code = line[1:].partition(" ")
                v = v.lower()
            else:                     # $dumpvars, $end, comments...
                continue
            ts = times.get(code)
            if ts is None:
                continue
            vs = values[code]
            if ts and ts[-1] == t:    # several changes at one time: keep the last
                vs[-1] = v
            elif not vs or vs[-1] != v:
                ts.append(t)
                vs.append(v)
            changes += 1
            if changes >= max_changes:
                w.truncated = True
                break
    w.end_time = t or 0
    return w
