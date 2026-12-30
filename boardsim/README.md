# boardsim: a virtual PYNQ-Z2

Run your design without the board. The IDE's **Simulate** button (⌘⇧R)
compiles the project with [Verilator](https://verilator.org) and shows a
drawing of the PYNQ-Z2 whose LEDs light up as your design drives them, whose
buttons and switches you can click, and a virtual monitor plugged into
HDMI OUT.

![The IDE simulating the HDMI colour bars](screenshot.png)

## What it simulates

| On the board | In the simulator |
|---|---|
| 125 MHz oscillator (pin H16) | exact, 8 ns period |
| LD0-LD3 green LEDs | brightness = fraction of time on, so PWM dimming shows |
| LD4, LD5 RGB LEDs | each colour pin's brightness, mixed |
| BTN0-BTN3 | hold with the mouse; right-click keeps one pressed |
| SW0, SW1 | click to flip |
| HDMI OUT | the TMDS pins are decoded like a monitor does (see below) |
| HDMI OUT hot-plug detect | click the connector to unplug/plug the monitor |
| PLL, MMCM, BUFG, OSERDESE2, ODDR, IDDR, IDELAYE2, IBUF/OBUF(DS), IOBUF | simulation models in `models/xilinx_cells.v` |

Not simulated (yet): HDMI IN, the Arduino/Pmod/Raspberry Pi headers, the
audio codec, and everything on the ARM side of the Zynq (DDR memory, UART,
Ethernet). A design that instantiates a primitive without a model stops the
build with an error naming it; add a model to `models/xilinx_cells.v`.

## How fast

Verilator turns your Verilog into C++ that evaluates the whole design on
every clock edge. On a laptop that's roughly 10-20 million edges a second:

- blinky (125 MHz): about 1/10 of real time, so LD0 blinks every ~1.5 s
  instead of every 0.13 s
- HDMI colour bars (25 MHz pixels, 125 MHz bit clock, every TMDS bit
  simulated): about 1/50 of real time, a new picture every ~1 s

Tiny designs could run faster than the real board; the **Real-time limit**
box (on by default) holds them back so blinking looks right.

## How it works

```
  your project              boardsim/build.py                 Verilator
  blinky.v, *.v   ─┐   writes sim_build/boardsim_top.v    compiles everything
  blinky.xdc      ─┼─▶ (connects your ports to the    ─▶   into one program:
  Makefile        ─┘    board by pin, see board.py)        sim_build/obj/boardsim
                                                                   │
  IDE Board panel  ◀── LED levels, HDMI frames (stdout) ───────────┤
                   ──▶ "btn 0 1", "sw 1 0", "trace" (stdin) ───────┘
```

1. **`build.py`** reads the Makefile (`PROJECT`, `ADDITIONAL_SOURCES`, ...)
   and the `.xdc`. Your `.xdc` says *port `led[0]` is on pin R14*;
   **`board.py`** says *pin R14 is LD0*. So whatever you call your ports, the
   simulator knows what they are connected to, just like the real board.
2. It writes a wrapper, `sim_build/boardsim_top.v`, that instantiates your top
   module and wires each port to a fixed set of board ports (`bs_led`,
   `bs_btn`, `bs_hdmi_d`, ...). Open it to see exactly what is connected.
3. Verilator compiles the wrapper, your sources, the Xilinx models and the
   harness, **`harness/sim_main.cpp`**, into a program. The harness is the
   board: it toggles the clock, applies button presses, measures LED
   brightness, and watches HDMI.
4. The IDE (`ide/fpga_ide/simpanel.py`) runs that program and draws what it
   reports. The message format is described at the top of `sim_main.cpp`
   and read by **`protocol.py`**.

### The virtual monitor

The harness doesn't peek inside your design for pixels; it reads the HDMI OUT
pins, like a real monitor:

1. The TMDS clock pair rises once per pixel, at the start of each 10-bit
   symbol.
2. Each data pair is sampled 10 times between two clock edges, in the middle
   of each bit.
3. Each symbol is decoded: one of the four control symbols (blanking, with
   hsync/vsync on the blue pair) or a pixel byte.
4. Runs of pixels become lines; the vsync pulse ends a frame.

So a mistake in your serializer, encoder or timing shows up as garbage or
"No signal", the same as on a real screen, and a picture in the simulator is
good evidence the board will show it too. (It is not proof: the simulator
doesn't model wire delays, so a design that fails timing on the chip can
still look fine here.) Only DVI-style video is decoded; HDMI data islands
(audio, infoframes) would come out as noise.

### PLL and serializer models

`models/xilinx_cells.v` holds short, commented models of the Xilinx blocks our
designs use. The PLL model reads the same parameters as the real one
(`CLKIN1_PERIOD`, `CLKFBOUT_MULT`, `CLKOUTn_DIVIDE`, ...) and produces those
frequencies after a short pretend lock time. The OSERDESE2 model shifts the
parallel word out one bit per clock edge, including the MASTER/SLAVE pair
used for 10-bit HDMI symbols. Each module's comment lists what it leaves out.

## Waveforms

**Record** (in the Board panel) writes every signal in the design to
`waves.vcd` in the project folder; click again to stop, and the file opens in
the IDE's waveform viewer. Recordings stop by themselves at 50 MB, which is
a few milliseconds of a 125 MHz design: zoom in with ⌘ + mouse wheel to see
individual clock edges. The file is a standard VCD, so GTKWave or Surfer open
it too.

## From the command line

Inside the toolchain shell (`nix develop ./toolchain`):

```sh
python -m boardsim hdl/blinky-pynq-z2 --ms 300
python -m boardsim hdl/hdmi-colorbars-pynq-z2 --frames 1 --png bars.png
python -m boardsim my-project --btn 0=1 --sw 1=1 --ms 50 --vcd waves.vcd
```

This runs as fast as it can (no real-time limit), prints the LEDs, and with
`--png` saves the last HDMI frame.

## Tests

`boardsim/test_boardsim.py`, run by `python -m pytest` at the repository
root. The simulations themselves (buttons to LEDs, blinky, the colour bars
picture checked pixel by pixel) run where `verilator` is on PATH, which it is
in `nix develop` at the repository root.
