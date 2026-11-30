"""Milestone 2: load a .bit file into the FPGA (PL) over JTAG.

    python program.py blinky.bit [ftdi-url]

This loads the FPGA's configuration RAM only: nothing is written to flash,
so a power cycle clears it.

Reference: Xilinx UG470 "7 Series FPGAs Configuration", JTAG configuration
chapter.  Zynq's PL uses the same configuration engine as Artix/Kintex.

The recipe
----------
 1. Find the PL in the chain (the ARM debug port shares it).
 2. JPROGRAM: wipe the current configuration.
 3. Poll INIT_B until the FPGA has finished clearing its memory.
 4. CFG_IN: select the configuration input as the data register.
 5. Stream the bitstream through Shift-DR, bit-reversed per byte.
 6. JSTART + >=2000 TCK cycles: run the FPGA's startup sequence.
 7. Check DONE.
"""

import struct
import sys
import time

from mpsse import Mpsse
from jtag import Jtag, Device, describe

# 6-bit 7-series JTAG instructions (UG470, "JTAG instructions" table)
IDCODE, CFG_IN, JPROGRAM, JSTART, BYPASS = 0x09, 0x05, 0x0B, 0x0C, 0x3F
XC7Z020 = 0x03727093            # IDCODE without the 4-bit silicon revision

# Bits in the value the PL's IR captures (what you read while shifting IR).
IR_INIT_B = 0x10                # bit 4: INIT_B pin (1 = ready for data)
IR_DONE = 0x20                  # bit 5: DONE pin   (1 = design running)


def parse_bit(data: bytes) -> bytes:
    """Return the raw configuration data inside a .bit file.

    Layout: a 2-byte length plus that many bytes of magic, 2 bytes (0x0001),
    then key/length/value fields 'a' (design name), 'b' (part), 'c' (date),
    'd' (time) with 2-byte big-endian lengths, and finally 'e' with a 4-byte
    length followed by the configuration data.
    """
    (magic_len,) = struct.unpack(">H", data[0:2])
    i = 2 + magic_len + 2                    # skip magic and the 0x0001 word
    while i < len(data):
        key = data[i:i + 1]
        i += 1
        if key == b"e":
            (n,) = struct.unpack(">I", data[i:i + 4])
            return data[i + 4:i + 4 + n]
        (n,) = struct.unpack(">H", data[i:i + 2])
        value = data[i + 2:i + 2 + n]
        if key in (b"a", b"b"):              # handy to see what you're loading
            print(f"  {'design' if key == b'a' else 'part'}: "
                  f"{value.rstrip(bytes(1)).decode(errors='replace')}")
        i += 2 + n
    raise ValueError("no configuration data ('e' field) in .bit file")


# Lookup table: _REV[b] is b with its 8 bits in the opposite order.
_REV = bytes(int(f"{b:08b}"[::-1], 2) for b in range(256))


def reverse_bits(data: bytes) -> bytes:
    """Reverse the bit order within each byte (0x01 -> 0x80, 0x0C -> 0x30).

    The FPGA expects each config byte MSB first, but MPSSE (like JTAG data
    in general) shifts LSB first, so we flip every byte before sending.
    """
    return data.translate(_REV)


def find_pl(j: Jtag) -> Device:
    """Step 1: scan the chain and return a Device for the XC7Z020."""
    ids = j.scan_idcodes()
    irlens = []
    for idc in ids:
        name, irlen = describe(idc)
        if irlen is None:
            raise RuntimeError(f"unknown device 0x{idc:08x} in chain: add it to jtag.KNOWN")
        irlens.append(irlen)
    for index, idc in enumerate(ids):
        if idc & 0x0FFFFFFF == XC7Z020:
            print(f"  found XC7Z020 at chain position {index} of {len(ids)}")
            return Device(j, irlens, index)
    raise RuntimeError(f"no XC7Z020 in chain: saw {[hex(x) for x in ids]}")


def status(pl: Device) -> int:
    """Read the PL's IR capture bits (INIT_B, DONE) without changing much.

    Loading BYPASS is harmless, and the bits shifted out while loading it
    are the status the IR captured.
    """
    s = pl.shift_ir(BYPASS, read=True)
    if s & 0b11 != 0b01:                  # IEEE 1149.1: IR always captures ...01
        raise IOError(f"bad IR capture 0x{s:02x}: JTAG wiring/chain is off")
    return s


def program(mpsse: Mpsse, bitstream: bytes) -> bool:
    """Configure the PL with raw config data.  Returns True if DONE went high."""
    j = Jtag(mpsse)
    pl = find_pl(j)

    # Step 2: JPROGRAM clears the configuration RAM (the LEDs stop here).
    pl.shift_ir(JPROGRAM)

    # Step 3: while clearing, the FPGA holds INIT_B low.  Wait for it to rise.
    for _ in range(100):
        if status(pl) & IR_INIT_B:
            break
        time.sleep(0.01)
    else:
        raise RuntimeError("INIT_B never went high after JPROGRAM")

    # Step 4: CFG_IN makes the configuration engine the data register.
    pl.shift_ir(CFG_IN)

    # Step 5: stream the data.  We do the DR shift by hand rather than with
    # Device.shift_dr, because a 4 MB Python int would be slow.
    # Every other device in the chain is in BYPASS, a 1-bit register that
    # our bits pass through.  Bits shifted first travel furthest toward TDO,
    # so: first `pl.before` padding bits (they end up in the bypass registers
    # between the PL and TDO), then the bitstream (it ends up in the PL), then
    # `pl.after` padding bits (bypass registers between TDI and the PL).
    # The very last bit of the whole shift goes out with TMS=1 to leave
    # Shift-DR.
    data = reverse_bits(bitstream)
    j.goto("SHIFT_DR")
    if pl.before:
        # Bits clocked first travel furthest (toward TDO), so these padding
        # bits end up in the BYPASS registers between the PL and TDO.
        mpsse.shift_bits(0, pl.before)
    mpsse.shift_bytes(data[:-1])          # the bulk, in 64 KB USB writes
    last = data[-1]
    if pl.after:
        # Devices between TDI and the PL: push the last byte in fully, then
        # the bypass padding, exiting Shift-DR on the very last padding bit.
        mpsse.shift_bits(last, 8)
        mpsse.shift_bits(0, pl.after, exit_last=True)
    else:
        mpsse.shift_bits(last, 8, exit_last=True)
    j.state = "EXIT1_DR"
    j.goto("IDLE")                        # via Update-DR

    # Step 6: JSTART runs the startup sequence, which is clocked by TCK, so
    # keep TCK running in Run-Test/Idle.  UG470 asks for at least 2000.
    pl.shift_ir(JSTART)
    mpsse.idle_clocks(2000)

    # Step 7: DONE goes high when the design is running.
    s = status(pl)
    print(f"  status: INIT_B={bool(s & IR_INIT_B)} DONE={bool(s & IR_DONE)}")
    return bool(s & IR_DONE)


def main(path, url=None):
    data = parse_bit(open(path, "rb").read())
    print(f"  {len(data)} bytes of configuration data")
    m = Mpsse(url) if url else Mpsse()
    print(f"  TCK = {m.frequency / 1e6:.2f} MHz")
    t0 = time.time()
    try:
        ok = program(m, data)
    finally:
        m.close()
    print(f"  took {time.time() - t0:.1f} s")
    print("DONE is high: configured!" if ok else "DONE stayed low: not configured")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main(*sys.argv[1:])
