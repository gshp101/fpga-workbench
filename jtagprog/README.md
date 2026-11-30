# jtagprog: Joe's JTAG programmer for the PYNQ-Z2

A small Python tool that talks to the board's FT2232H in MPSSE mode, drives
the JTAG chain, and loads `.bit` files (`program.py`).

## Setup

```
nix develop          # at the repository root: Python + pyftdi + PySide6 + pytest
cd jtagprog
python -m pytest     # simulator tests, all 6 should pass
python scan.py       # milestone 1, needs the board plugged in
```

## Layout, bottom to top

| File | What it does | Status |
|---|---|---|
| `mpsse.py` | FTDI opcodes, wiggles TCK/TMS/TDI, reads TDO | done |
| `jtag.py` | TAP state machine, IR/DR shifts, chain + BYPASS handling | done |
| `scan.py` | Milestone 1: list the devices on the chain | done |
| `program.py` | Milestone 2: load a bitstream | done, commented step by step |
| `sim.py` | Fake FTDI + chain, so you can test without hardware | done |
| `test_*.py` | Tests against the simulator | done |

## The concepts in one page

**JTAG** is four wires: TCK (clock), TMS (mode select), TDI (data in), and
TDO (data out). Every device on the chain has a *TAP controller*, a
16-state machine stepped by TMS on each clock. All devices share TCK and
TMS, and TDI→TDO is daisy-chained through them, so the chain behaves like
one long shift register.

Each device has two kinds of register you shift through:
- **IR**, the instruction register, which picks the operation (IDCODE, BYPASS,
  CFG_IN...). Zynq's ARM debug port has a 4-bit IR, the FPGA fabric (PL) a 6-bit one.
- **DR**, the data register: whatever the current instruction selected.
  BYPASS is a 1-bit DR, which is how you "skip" devices you're not talking to.

Shifting always happens in the Shift-IR/Shift-DR states, LSB first. The
last bit is sent with TMS=1, which is how you leave the shift state.

**MPSSE** is the FTDI chip's engine that turns opcode bytes from USB into
JTAG clocking (see the top of `mpsse.py`). Batching many opcodes into one
USB write is what makes it fast.

## Chain on your board

`openFPGALoader --detect` found two devices: ARM DAP `0x4ba00477` (IR=4)
and XC7Z020 `0x3727093` (IR=6). `scan.py` prints them in *physical* order
(index 0 = nearest TDO), which is the order `jtag.Device` needs.

## Exercises

1. Time it, then speed it up: raise the TCK frequency in `Mpsse(...)` (the
   FT2232H tops out at 30 MHz), and batch more writes.
2. Read back the FPGA's status register with CFG_OUT (UG470 has the packet).
3. Add `--verify`, or a progress bar.
4. Read the XADC temperature sensor over JTAG (instruction XADC_DRP).
