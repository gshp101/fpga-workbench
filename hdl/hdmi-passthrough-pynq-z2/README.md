# HDMI pass-through (PYNQ-Z2)

A Raspberry Pi goes into **HDMI IN**, a monitor into **HDMI OUT**, and the
Pi's picture appears on the monitor. In between, every pixel is decoded to
plain red, green and blue, so this is the place to start changing the picture.
Hold **BTN0** and the colours invert.

**Status:** passes simulation and builds with good timing, but has not been
run on a real board yet.

## Try it

You need the board, a Raspberry Pi with its own power supply, a monitor and
two HDMI cables. (A Pi 3 has a full-size HDMI socket. On a Pi 4, use a
micro-HDMI cable in the socket next to the USB-C power.)

Run the [colour bars](../hdmi-colorbars-pynq-z2/README.md) first if you
haven't: they test the monitor half on its own.

1. Connect the Pi to **HDMI IN** and the monitor to **HDMI OUT**.
2. Build and load the design. In the IDE, open this folder and press Build,
   then Program. Or in a terminal, from the repository folder:

   ```sh
   cd hdl/hdmi-passthrough-pynq-z2
   nix develop ../../toolchain --command make
   nix develop ../.. --command python3 ../../jtagprog/program.py hdmi_passthrough.bit
   ```

3. Switch on the Pi. (If it was already on, that's fine too: the design acts
   like a monitor being plugged in.)

The Pi thinks it is connected to a 640x480 monitor called "FPGA PASSTHRU", so
its desktop will be small and chunky. That's expected.

## The LEDs, if the screen stays black

They come on in this order, so the first dark one shows where it stops.

| LED | On means | If it stays dark |
|---|---|---|
| LD0 | The Pi read our monitor description (EDID) | Check the cable is in HDMI IN and the Pi is on. Restart the Pi with the design already loaded |
| LD1 | Locked to the Pi's pixel clock | The Pi isn't sending, or sends another resolution. See below |
| LD2 | All three colours are being received | Try another, shorter cable, and tell us: it's a problem we can debug |
| LD3 | Blinks about once a second: frames are passing | |

All four fine but no picture: the problem is on the monitor side. Load the
colour bars to check it.

### Forcing the Pi to 640x480

If LD0 is on but LD1 isn't, tell the Pi outright. On the Pi (or on its SD card
in your Mac), open `cmdline.txt` in the boot partition (on the Pi it is
`/boot/firmware/cmdline.txt`, or `/boot/cmdline.txt` on older versions) and
add this to the end of the existing line, after a space. Keep everything on
one line:

```
video=HDMI-A-1:640x480@60D
```

Then restart the Pi. To undo it, remove it again.

Over SSH, `cat /sys/class/drm/card?-HDMI-A-1/modes` lists what the Pi thinks
the monitor can do; it should say `640x480`.

## Files, in the order the picture flows through them

| File | What it does |
|---|---|
| `edid_rom.v` | Answers the Pi's question "what kind of monitor are you?" over I2C (`gen_edid.py` makes its table) |
| `input_clocks.v` | A PLL locks onto the Pi's pixel clock; a watchdog restarts it when the Pi disappears |
| `tmds_receiver.v` | One per colour: finds the best moment to sample and where each 10-bit symbol starts |
| `tmds_decoder.v` | 10-bit symbol -> 8-bit colour, or hsync/vsync |
| `channel_align.v` | Lines the three colours up with each other |
| `hdmi_passthrough.v` | Top module. **Section 5 has the picture as plain RGB; change it there** |
| `../hdmi-colorbars-pynq-z2/tmds_encoder.v`, `tmds_serializer.v` | The way out, shared with the colour bars |
| `sim/tb_passthrough.sv` | Simulation test, see below |

## What it can't do

- **Other resolutions.** The PLL accepts pixel clocks of 20 to 40 MHz, and the
  EDID only offers 640x480.
- **Sound.** The EDID says "DVI monitor", so the Pi sends only video.
- **Copy-protected sources** (HDCP: cable boxes, streaming sticks, Blu-ray).
  The design doesn't take part in HDCP, so they show nothing.

## The simulation test

```sh
nix develop ../..#sim --command make sim
```

A pretend Pi reads the EDID and sends real 640x480 frames, with each colour
skewed by a different amount and jittering edges; a pretend monitor compares
every pixel that comes out. It also presses BTN0, and unplugs and replugs the
Pi. It takes a few minutes and prints `PASS` at the end.

The IDE's **Simulate** button doesn't help here: the simulated board has
nothing plugged into HDMI IN, so its monitor stays dark.
