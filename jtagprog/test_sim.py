"""Run with:  python -m pytest test_sim.py   (no board needed)"""
from mpsse import Mpsse
from jtag import Jtag, Device
from sim import FakeFtdi, SimTap, SimXilinx


def chain(pl_first):
    arm, pl = SimTap(0x4BA00477, 4), SimXilinx()
    devs = [pl, arm] if pl_first else [arm, pl]
    return FakeFtdi(devs), pl


def test_scan_both_orders():
    for pl_first in (False, True):
        fake, _ = chain(pl_first)
        ids = Jtag(Mpsse(ftdi=fake)).scan_idcodes()
        want = [0x23727093, 0x4BA00477] if pl_first else [0x4BA00477, 0x23727093]
        assert ids == want


def test_device_idcode_via_ir():
    for pl_first in (False, True):
        fake, _ = chain(pl_first)
        j = Jtag(Mpsse(ftdi=fake))
        j.reset()
        irlens = [6, 4] if pl_first else [4, 6]
        pl = Device(j, irlens, 0 if pl_first else 1)
        status = pl.shift_ir(0x09, read=True)
        assert status & 0b11 == 0b01
        assert pl.shift_dr(0, 32, read=True) == 0x23727093
