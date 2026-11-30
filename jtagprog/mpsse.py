"""Layer 1: talk to the FT2232H in MPSSE mode and wiggle the four JTAG wires.

MPSSE ("Multi-Protocol Synchronous Serial Engine") is a little state machine
inside the FTDI chip.  We send it opcode bytes over USB, and it toggles pins
for us at up to 30 MHz.  The PYNQ-Z2 wires channel A like this:

    ADBUS0 = TCK  (out)   clock
    ADBUS1 = TDI  (out)   data from us into the chain
    ADBUS2 = TDO  (in)    data from the chain back to us
    ADBUS3 = TMS  (out)   steers every TAP's state machine

The opcodes we use (FTDI application note AN_108 has the full list):

    0x4B len b          clock len+1 TMS bits out (bits 0-6 of b, LSB first);
                        bit 7 of b is held on TDI the whole time
    0x6B len b          same, but also sample TDO -> 1 byte back
    0x19 lenL lenH ...  clock len+1 *bytes* out on TDI, LSB first
    0x39 lenL lenH ...  same, and sample TDO -> len+1 bytes back
    0x1B len b          clock len+1 *bits* (1-8) out on TDI, LSB first
    0x3B len b          same, and sample TDO -> 1 byte back
    0x87                "send immediate": flush read data back to the host

Data changes on the falling edge of TCK and TDO is sampled on the rising
edge, which is what JTAG wants.

Quirk: for the bit-mode reads (0x3B, 0x6B) the sampled bits arrive in the
*top* of the returned byte, so n bits read are `byte >> (8 - n)`.

Everything here works with "bit vectors" held as Python ints, LSB = first bit
on the wire, plus an explicit length.  Big bitstreams use bytes instead.
"""

from pyftdi.ftdi import Ftdi

# Pin directions: 1 = output.  TCK, TDI, TMS out; TDO in.
TCK, TDI, TDO, TMS = 0x01, 0x02, 0x04, 0x08
DIRECTION = TCK | TDI | TMS
INITIAL = TMS            # idle with TMS high (keeps TAPs heading to Reset)

DEFAULT_URL = "ftdi://ftdi:2232h/1"   # 0403:6010, interface 1 = channel A

MAX_CHUNK = 65536                     # bytes per 0x19/0x39 command


class Mpsse:
    def __init__(self, url=DEFAULT_URL, frequency=6e6, ftdi=None):
        # `ftdi` lets tests pass in a simulator instead of real hardware.
        self.ftdi = ftdi or Ftdi()
        self.frequency = self.ftdi.open_mpsse_from_url(
            url, direction=DIRECTION, initial=INITIAL, frequency=frequency)

    def close(self):
        self.ftdi.close()

    # ---- low-level helpers --------------------------------------------------

    def _write(self, cmd):
        self.ftdi.write_data(bytes(cmd))

    def _read(self, n):
        self._write([0x87])                          # flush
        data = self.ftdi.read_data_bytes(n, attempt=50)
        if len(data) != n:
            raise IOError(f"expected {n} bytes from FTDI, got {len(data)}")
        return bytes(data)

    # ---- TMS: move the TAP state machines ----------------------------------

    def clock_tms(self, tms_bits, count, tdi=1, read=False):
        """Clock `count` TMS bits (LSB first).  TDI is held at `tdi`.

        With read=True, returns the TDO bits sampled (as an int, LSB first).
        """
        result, shift = 0, 0
        while count > 0:
            n = min(count, 7)                       # max 7 TMS bits per opcode
            b = (tms_bits & ((1 << n) - 1)) | (0x80 if tdi else 0)
            self._write([0x6B if read else 0x4B, n - 1, b])
            if read:
                result |= (self._read(1)[0] >> (8 - n)) << shift
            tms_bits >>= n
            count -= n
            shift += n
        return result if read else None

    # ---- TDI/TDO: shift data with TMS held low ------------------------------

    def shift_bits(self, value, nbits, read=False, exit_last=False):
        """Shift `nbits` of `value` (int, LSB first) through TDI.

        If exit_last, the final bit goes out with TMS=1, which is how you leave
        Shift-IR / Shift-DR (it lands you in Exit1).  Returns TDO bits if read.
        """
        if nbits == 0:
            return 0
        body = nbits - 1 if exit_last else nbits
        out, got = 0, 0
        # whole bytes first, then leftover bits
        nbytes = body // 8
        if nbytes:
            data = value.to_bytes((nbits + 7) // 8, "little")[:nbytes]
            r = self.shift_bytes(data, read=read)
            if read:
                out = int.from_bytes(r, "little")
            got = nbytes * 8
        rest = body - got
        if rest:
            b = (value >> got) & ((1 << rest) - 1)
            self._write([0x3B if read else 0x1B, rest - 1, b])
            if read:
                out |= (self._read(1)[0] >> (8 - rest)) << got
            got += rest
        if exit_last:
            last = (value >> got) & 1
            bit = self.clock_tms(1, 1, tdi=last, read=read)
            if read:
                out |= bit << got
        return out if read else None

    def shift_bytes(self, data, read=False):
        """Shift whole bytes, LSB of each byte first, TMS held low."""
        out = bytearray()
        for i in range(0, len(data), MAX_CHUNK):
            chunk = data[i:i + MAX_CHUNK]
            n = len(chunk) - 1
            self._write(bytes([0x39 if read else 0x19, n & 0xFF, n >> 8]) + chunk)
            if read:
                out += self._read(len(chunk))
        return bytes(out) if read else None

    def idle_clocks(self, count):
        """Clock TCK `count` times with TMS=0 (stays in Run-Test/Idle)."""
        while count > 0:
            n = min(count, 7)
            self._write([0x4B, n - 1, 0x00])
            count -= n
