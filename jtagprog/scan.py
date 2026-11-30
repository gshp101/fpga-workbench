"""Milestone 1: list the devices on the JTAG chain.

    python scan.py

Expected on a PYNQ-Z2 (one of the two will come out first; this tells you
the chain order, which the loader needs):
    0: 0x4ba00477  ARM Cortex-A9 DAP     IR=4
    1: 0x?3727093  Xilinx XC7Z020 (PL)   IR=6
"""
import sys
from mpsse import Mpsse
from jtag import Jtag, describe


def main(url=None):
    m = Mpsse(url) if url else Mpsse()
    print(f"MPSSE open, TCK = {m.frequency / 1e6:.2f} MHz")
    j = Jtag(m)
    ids = j.scan_idcodes()
    if not ids:
        print("no devices found: check cable, power and the JP1 jumper")
    for i, idc in enumerate(ids):
        name, irlen = describe(idc)
        print(f"{i}: 0x{idc:08x}  {name:22s} IR={irlen}")
    m.close()


if __name__ == "__main__":
    main(*sys.argv[1:])
