# HDMI colour bars (PYNQ-Z2)

Sends a 640x480 test picture out of the board's **HDMI OUT** port, with no
processor and no IP cores: just Verilog you can read.

What you should see on the monitor:

- top two thirds: 8 colour bars, white, yellow, cyan, green, magenta, red,
  blue, black (left to right)
- bottom third: a grey ramp from black (left) to white (right)
- a thin white frame around the edge (if part of it is missing, the monitor
  is cropping the picture, which is called overscan; that's the monitor, not
  the design)

## Files, in the order the picture flows through them

| File | What it does |
|---|---|
| `hdmi_clocks.v` | A PLL turns the 125 MHz board clock into a 25 MHz pixel clock and a 125 MHz bit clock |
| `video_timing.v` | Counts pixels and lines (800 x 525 per frame, 640 x 480 visible), makes hsync, vsync and "visible" |
| `hdmi_colorbars.v` | Top module: picks each pixel's colour and wires everything together |
| `tmds_encoder.v` | TMDS line code: 8 colour bits -> 10 wire bits, with DC balance and sync symbols |
| `tmds_serializer.v` | Two chained OSERDESE2 blocks shift 10 bits out per pixel at 250 Mbit/s |
| `hdmi_colorbars.xdc` | Which chip pins are the HDMI pairs, LEDs and clock |
| `sim/tb_tmds.v` | Simulation test of the encoder and timing (optional, see below) |

## Build, load, check

In a terminal, from the repository folder:

```sh
cd hdl/hdmi-colorbars-pynq-z2
nix develop ../../toolchain --command make     # -> hdmi_colorbars.bit
nix develop ../.. --command python3 ../../jtagprog/program.py hdmi_colorbars.bit
```

(If you use the `.venv` instead of Nix for Python, the second line is
`../../.venv/bin/python ../../jtagprog/program.py hdmi_colorbars.bit`.)

Or open this folder in the IDE (File > Open Project) and press Build, then
Program.

No board or monitor handy? Press **Simulate** in the IDE instead: the
simulated HDMI monitor shows the bars after a few seconds (the simulator
decodes the real TMDS pins, so it exercises everything down to the
serializers).

The bitstream lives only in the FPGA's memory, so it is gone when the board
loses power; load it again after a power cycle.

Plug an HDMI cable from the board's **HDMI OUT** (not HDMI IN) to a monitor
or TV, and pick that input on the monitor.

## The LEDs, if the screen stays black

| LED | Meaning |
|---|---|
| LD0 | Blinks about once a second: the pixel clock is running |
| LD1 | On: the PLL has locked |
| LD2 | The HDMI hot-plug-detect line as the FPGA reads it (on some boards inverted) |
| LD3 | On: reset released, pixels flowing |

- LD0 dark: the design isn't running. Check the program step said done.
- LD0 blinks but "No signal": check the cable is in HDMI OUT, and try
  another monitor input or another monitor. Some TVs take a few seconds.
- Picture but wrong colours or sparkles: tell us; it's a timing or wiring
  problem we can debug.

## Optional: run the simulation

The simulation checks the TMDS encoder against a decoder (100,000 random
bytes) and counts one frame of video timing. It needs Icarus Verilog:

```sh
cd sim
nix shell nixpkgs#iverilog --command sh -c \
  'iverilog -o tb tb_tmds.v ../tmds_encoder.v ../video_timing.v && vvp tb'
```

It prints `PASS` at the end.

## Why 25 MHz and not 25.175 MHz

The standard 640x480 @ 60 Hz pixel clock is 25.175 MHz. The PLL can make
25.000 MHz exactly from 125 MHz, which gives 59.5 frames per second; every
monitor we know of accepts that. It also means the picture is sent as DVI
(video only, no audio), which every HDMI input accepts.
