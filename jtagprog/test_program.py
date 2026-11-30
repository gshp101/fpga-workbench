"""Checks program.py against the simulator:  python -m pytest test_program.py"""
import struct
import pytest
from mpsse import Mpsse
from sim import FakeFtdi, SimTap, SimXilinx
import program

# A tiny fake config payload: padding, bus-width words, sync word, some data.
PAYLOAD = (b"\xff" * 16 + bytes.fromhex("000000bb11220044") + b"\xff" * 8 +
           bytes.fromhex("aa995566") + bytes(range(64)))


def fake_bit_file(payload=PAYLOAD):
    def field(key, text):
        return key + struct.pack(">H", len(text)) + text
    hdr = struct.pack(">H", 9) + bytes.fromhex("0ff00ff00ff00ff000") + struct.pack(">H", 1)
    hdr += field(b"a", b"blinky;UserID=0XFFFFFFFF\0") + field(b"b", b"7z020clg400\0")
    hdr += field(b"c", b"2026/11/29\0") + field(b"d", b"19:30:00\0")
    return hdr + b"e" + struct.pack(">I", len(payload)) + payload


def test_parse_bit():
    assert program.parse_bit(fake_bit_file()) == PAYLOAD


def test_reverse_bits():
    assert program.reverse_bits(bytes([0x01, 0x0C, 0xAA, 0xFF])) == bytes([0x80, 0x30, 0x55, 0xFF])


@pytest.mark.parametrize("pl_first", [False, True])
def test_program_configures(pl_first):
    pl, arm = SimXilinx(), SimTap(0x4BA00477, 4)
    fake = FakeFtdi([pl, arm] if pl_first else [arm, pl])
    assert program.program(Mpsse(ftdi=fake), PAYLOAD) is True
    assert pl.done
    # the FPGA must have received the bytes from the sync word onward, intact
    sync = PAYLOAD.index(bytes.fromhex("aa995566"))
    assert pl.received_bytes()[:len(PAYLOAD) - sync] == PAYLOAD[sync:]
