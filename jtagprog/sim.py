"""A fake FT2232H + JTAG chain, so you can test code without the board.

It understands the same MPSSE opcodes mpsse.py sends, clocks a simulated
chain bit by bit, and models just enough of a Xilinx 7-series config port
(JPROGRAM / CFG_IN / JSTART, DONE and INIT in the IR capture value) to tell
whether a bitstream "would have" configured.

    from sim import FakeFtdi, SimTap, SimXilinx
    fake = FakeFtdi([SimTap(0x4BA00477, 4), SimXilinx()])   # [0] = nearest TDO
    m = Mpsse(ftdi=fake)
"""

from jtag import NEXT

SYNC_BITS = format(0xAA995566, "032b")     # Xilinx sync word, MSB first


class SimTap:
    """A generic device: IR, IDCODE and BYPASS only."""

    IDCODE, BYPASS = None, None             # filled per instance

    def __init__(self, idcode, irlen, idcode_instr=None):
        self.idcode, self.irlen = idcode, irlen
        self.instr_idcode = idcode_instr if idcode_instr is not None else (1 << irlen) - 2
        self.ir = self.instr_idcode
        self.sr, self.srlen = 0, 1

    def reset(self):
        self.ir = self.instr_idcode

    def ir_capture(self):
        return 0b01                         # IEEE 1149.1: IR captures ...01

    def dr_capture(self):
        if self.ir == self.instr_idcode:
            return self.idcode, 32
        return 0, 1                         # BYPASS

    def dr_bit_in(self, bit):
        pass                                # hook for config-style registers

    def ir_update(self):
        pass

    def idle_clock(self):
        pass


class SimXilinx(SimTap):
    """XC7Z020 PL TAP with a toy configuration engine."""

    IDCODE, CFG_IN, JPROGRAM, JSTART, BYPASS = 0x09, 0x05, 0x0B, 0x0C, 0x3F

    def __init__(self, idcode=0x23727093):
        super().__init__(idcode, 6, idcode_instr=self.IDCODE)
        self.done = False
        self.init_b = True
        self.cfg_bits = []
        self.startup_clocks = 0

    def ir_capture(self):
        return (self.done << 5) | (self.init_b << 4) | 0b01

    def dr_capture(self):
        if self.ir == self.IDCODE:
            return self.idcode, 32
        if self.ir == self.CFG_IN:
            return 0, 1                     # bits stream into dr_bit_in
        return 0, 1

    def dr_bit_in(self, bit):
        if self.ir == self.CFG_IN:
            self.cfg_bits.append(bit)

    def ir_update(self):
        if self.ir == self.JPROGRAM:        # wipe configuration
            self.done, self.cfg_bits = False, []
        if self.ir == self.JSTART:
            self.startup_clocks = 0

    def idle_clock(self):
        if self.ir == self.JSTART:
            self.startup_clocks += 1
            if self.startup_clocks >= 2000 and self.has_sync():
                self.done = True

    def has_sync(self):
        return SYNC_BITS in "".join(map(str, self.cfg_bits))

    def received_bytes(self):
        """Config bytes as the FPGA saw them (first bit = MSB of each byte)."""
        s = "".join(map(str, self.cfg_bits))
        i = s.find(SYNC_BITS)
        if i < 0:
            return b""
        s = s[i:]
        return bytes(int(s[k:k + 8], 2) for k in range(0, len(s) - 7, 8))


class FakeFtdi:
    """Stands in for pyftdi.ftdi.Ftdi in Mpsse(ftdi=...)."""

    def __init__(self, devices):
        self.devs = devices                 # [0] = nearest TDO
        self.state = "RESET"
        self.rx = bytearray()
        self.tck_count = 0

    # pyftdi API surface that mpsse.py uses
    def open_mpsse_from_url(self, url, direction=0, initial=0, frequency=6e6):
        return frequency

    def close(self):
        pass

    def read_data_bytes(self, n, attempt=1):
        out, self.rx = self.rx[:n], self.rx[n:]
        return out

    def write_data(self, data):
        d, i = bytes(data), 0
        while i < len(d):
            op = d[i]
            if op in (0x4B, 0x6B):                       # TMS bits
                n, b = d[i + 1] + 1, d[i + 2]
                tdi, got = b >> 7, 0
                for k in range(n):
                    got |= self._clock((b >> k) & 1, tdi) << k
                if op == 0x6B:
                    self.rx.append((got << (8 - n)) & 0xFF)
                i += 3
            elif op in (0x1B, 0x3B):                     # data bits
                n, b = d[i + 1] + 1, d[i + 2]
                got = 0
                for k in range(n):
                    got |= self._clock(0, (b >> k) & 1) << k
                if op == 0x3B:
                    self.rx.append((got << (8 - n)) & 0xFF)
                i += 3
            elif op in (0x19, 0x39):                     # data bytes
                n = (d[i + 1] | (d[i + 2] << 8)) + 1
                payload = d[i + 3:i + 3 + n]
                for byte in payload:
                    got = 0
                    for k in range(8):
                        got |= self._clock(0, (byte >> k) & 1) << k
                    if op == 0x39:
                        self.rx.append(got)
                i += 3 + n
            elif op == 0x87:
                i += 1
            else:
                raise ValueError(f"sim: unsupported MPSSE opcode 0x{op:02x}")

    # one rising TCK edge across the whole chain
    def _clock(self, tms, tdi):
        self.tck_count += 1
        st = self.state
        tdo = self.devs[0].sr & 1 if st in ("SHIFT_DR", "SHIFT_IR") else 0
        if st in ("SHIFT_DR", "SHIFT_IR"):
            carry = tdi                                  # enters at the TDI end
            for dev in reversed(self.devs):
                out = dev.sr & 1
                if st == "SHIFT_DR":
                    dev.dr_bit_in(carry)
                dev.sr = (dev.sr >> 1) | (carry << (dev.srlen - 1))
                carry = out
        elif st == "CAPTURE_IR":
            for dev in self.devs:
                dev.sr, dev.srlen = dev.ir_capture(), dev.irlen
        elif st == "CAPTURE_DR":
            for dev in self.devs:
                dev.sr, dev.srlen = dev.dr_capture()
        elif st == "IDLE":
            for dev in self.devs:
                dev.idle_clock()
        new = NEXT[st][tms]
        if new == "RESET" and st != "RESET":
            for dev in self.devs:
                dev.reset()
        if new == "UPDATE_IR":
            for dev in self.devs:
                dev.ir = dev.sr & ((1 << dev.irlen) - 1)
                dev.ir_update()
        self.state = new
        return tdo
