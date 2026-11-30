"""Layer 2: the JTAG TAP state machine and a multi-device chain.

Every JTAG device has a TAP controller: a 16-state machine that advances on
each rising TCK edge, steered only by TMS.  All devices in a chain share TCK
and TMS, so they move in lockstep.  The states that matter to us:

    Test-Logic-Reset --0--> Run-Test/Idle --1--> Select-DR --0--> Capture-DR
                                                    |                  |0
                                                    1             Shift-DR  (loops on 0)
                                                    v                  |1
                                                Select-IR          Exit1-DR --1--> Update-DR
                                                 ... same shape for the IR side ...

  * IR (instruction register): picks *what* the device does (IDCODE, BYPASS,
    CFG_IN ...).  Capture-IR loads a status pattern, Update-IR applies it.
  * DR (data register): whichever register the current instruction selected.
    Capture-DR loads it, Shift-DR streams it out on TDO while new bits come
    in on TDI, Update-DR latches the new bits.
  * Five TMS=1 clocks reach Test-Logic-Reset from *any* state.  After reset
    each device's instruction is IDCODE (or BYPASS if it has none).

The chain:  TDI -> dev[n-1] -> ... -> dev[1] -> dev[0] -> TDO
Index 0 is nearest TDO, so its bits come out first.  When we talk to one
device, every other device is put in BYPASS, which makes its DR 1 bit long.
"""

from mpsse import Mpsse

# --- TAP state machine -------------------------------------------------------
# NEXT[state] = (state after TMS=0, state after TMS=1)
NEXT = {
    "RESET":      ("IDLE", "RESET"),
    "IDLE":       ("IDLE", "SELECT_DR"),
    "SELECT_DR":  ("CAPTURE_DR", "SELECT_IR"),
    "CAPTURE_DR": ("SHIFT_DR", "EXIT1_DR"),
    "SHIFT_DR":   ("SHIFT_DR", "EXIT1_DR"),
    "EXIT1_DR":   ("PAUSE_DR", "UPDATE_DR"),
    "PAUSE_DR":   ("PAUSE_DR", "EXIT2_DR"),
    "EXIT2_DR":   ("SHIFT_DR", "UPDATE_DR"),
    "UPDATE_DR":  ("IDLE", "SELECT_DR"),
    "SELECT_IR":  ("CAPTURE_IR", "RESET"),
    "CAPTURE_IR": ("SHIFT_IR", "EXIT1_IR"),
    "SHIFT_IR":   ("SHIFT_IR", "EXIT1_IR"),
    "EXIT1_IR":   ("PAUSE_IR", "UPDATE_IR"),
    "PAUSE_IR":   ("PAUSE_IR", "EXIT2_IR"),
    "EXIT2_IR":   ("SHIFT_IR", "UPDATE_IR"),
    "UPDATE_IR":  ("IDLE", "SELECT_DR"),
}


def tms_path(src, dst):
    """Shortest TMS sequence from src to dst (breadth-first search).

    Returns (bits, count) with the first TMS bit in the LSB.
    """
    if src == dst:
        return 0, 0
    frontier = [(src, 0, 0)]
    seen = {src}
    while frontier:
        nxt = []
        for state, bits, n in frontier:
            for tms in (0, 1):
                s = NEXT[state][tms]
                b = bits | (tms << n)
                if s == dst:
                    return b, n + 1
                if s not in seen:
                    seen.add(s)
                    nxt.append((s, b, n + 1))
        frontier = nxt
    raise ValueError(f"no path {src} -> {dst}")


# Known devices: idcode (ignoring the top 4 "version" bits) -> (name, IR length)
KNOWN = {
    0x0BA00477: ("ARM Cortex-A9 DAP", 4),
    0x03727093: ("Xilinx XC7Z020 (PL)", 6),
}


def describe(idcode):
    return KNOWN.get(idcode & 0x0FFFFFFF, (f"unknown 0x{idcode:08x}", None))


class Jtag:
    """A TAP-level view of the chain: moves state, shifts IR/DR."""

    def __init__(self, mpsse: Mpsse):
        self.m = mpsse
        self.state = None

    def reset(self):
        self.m.clock_tms(0b11111, 5)      # 5 x TMS=1 -> RESET from anywhere
        self.state = "RESET"
        self.goto("IDLE")

    def goto(self, dst):
        bits, n = tms_path(self.state, dst)
        if n:
            self.m.clock_tms(bits, n)
        self.state = dst

    def shift_ir(self, value, nbits, read=False):
        """Raw IR shift across the whole chain; ends in Run-Test/Idle."""
        self.goto("SHIFT_IR")
        r = self.m.shift_bits(value, nbits, read=read, exit_last=True)
        self.state = "EXIT1_IR"
        self.goto("IDLE")
        return r

    def shift_dr(self, value, nbits, read=False):
        """Raw DR shift across the whole chain; ends in Run-Test/Idle."""
        self.goto("SHIFT_DR")
        r = self.m.shift_bits(value, nbits, read=read, exit_last=True)
        self.state = "EXIT1_DR"
        self.goto("IDLE")
        return r

    def scan_idcodes(self, max_devices=16):
        """Read every device's IDCODE straight after reset.

        After reset each DR is a 32-bit IDCODE (whose LSB is always 1) or a
        1-bit BYPASS (always 0).  We shift ones in and read until we see our
        own ones coming back out (0xFFFFFFFF), which means the chain is empty.
        Returns idcodes in chain order: index 0 = nearest TDO.
        """
        self.reset()
        self.goto("SHIFT_DR")
        found = []
        for _ in range(max_devices):
            first = self.m.shift_bits(1, 1, read=True)
            if first == 0:                 # a BYPASS-only device: 1 bit of 0
                found.append(0)
                continue
            rest = self.m.shift_bits((1 << 31) - 1, 31, read=True)
            idcode = (rest << 1) | 1
            if idcode == 0xFFFFFFFF:
                break
            found.append(idcode)
        self.reset()                        # leave Shift-DR cleanly
        return found


class Device:
    """One device in the chain, with every other device held in BYPASS."""

    def __init__(self, jtag, chain_irlens, index):
        # chain_irlens: IR length of each device, index 0 = nearest TDO
        self.j = jtag
        self.irlens = chain_irlens
        self.index = index
        self.irlen = chain_irlens[index]
        self.before = index                          # devices between us and TDO
        self.after = len(chain_irlens) - index - 1   # devices between us and TDI

    def shift_ir(self, instr, read=False):
        """Load `instr` into this device's IR, BYPASS (all 1s) into the rest.

        Bits shifted first travel furthest, i.e. land in dev[0].  So the
        chain IR value is built from dev[0] up.  Returns this device's
        captured IR bits if read (on Xilinx parts these are status flags).
        """
        value, pos, mypos = 0, 0, 0
        for i, n in enumerate(self.irlens):
            v = instr if i == self.index else (1 << n) - 1
            if i == self.index:
                mypos = pos
            value |= v << pos
            pos += n
        r = self.j.shift_ir(value, pos, read=read)
        if read:
            return (r >> mypos) & ((1 << self.irlen) - 1)

    def shift_dr(self, value, nbits, read=False):
        """Shift this device's DR; each other device adds a 1-bit BYPASS.

        The `before` bypass bits must be shifted first so our data lands in
        our own register, and they also come out first on TDO.
        """
        full = value << self.before
        r = self.j.shift_dr(full, nbits + self.before + self.after, read=read)
        if read:
            return (r >> self.before) & ((1 << nbits) - 1)
