# Lesson 9: Video timing

**You'll learn:** how a video signal is laid out in time, and how two
counters produce it. This is the backbone of every video design, including
your HDMI pass-through later.

## A picture is a stream of pixels

The monitor doesn't receive a picture all at once. It receives one pixel per
pixel clock, line by line, top to bottom, like the beam of an old CRT
painting the screen. Between lines and between frames, the beam needed time
to fly back, and that **blanking** time is still part of the standard even
though flat screens don't need it:

```
         x = 0                   639 640                     799
  y = 0  +------------------------+---------------------------+
         |                        |                           |
         |     visible area       |    horizontal blanking    |
         |     640 x 480          | front | hsync | back      |
         |     de = 1             | porch | pulse | porch     |
         |                        | 16    | 96    | 48        |
    479  +------------------------+---------------------------+
    480  |   vertical blanking: 10 lines front porch,         |
         |   2 lines vsync pulse, 33 lines back porch         |
    524  +----------------------------------------------------+
```

- **x** counts pixels along a line: 0 to 799, of which 0 to 639 are visible.
- **y** counts lines: 0 to 524, of which 0 to 479 are visible.
- **de** ("data enable") is 1 on the visible pixels.
- **hsync** is 0 during the horizontal sync pulse (x = 656 to 751) and 1
  the rest of the time. It tells the monitor "a new line is starting".
- **vsync** is 0 during lines 490 and 491: "a new frame is starting".

800 × 525 = 420,000 pixel clocks a frame. At 25 MHz, that's 59.5 frames a
second. This mode, "640×480p60", is the one every HDMI monitor must accept.

## How the rest of the design uses it

The video lessons share the plumbing from `hdl/hdmi-colorbars-pynq-z2`,
already copied into your project:

```
125 MHz -> hdmi_clocks.v -> 25 MHz pixel clock -> video_timing.v -> x, y, de, hsync, vsync
                         -> 125 MHz bit clock                         |
                                                     colour of (x, y) |
                                                                      v
                                                          hdmi_out.v -> HDMI pins
```

`hdmi_out.v` encodes and serializes. Your job is the timing generator in
the middle. (`hdl/hdmi-colorbars-pynq-z2/video_timing.v` is a finished one.
Try writing yours before you look at it.)

## Your task

Finish `video_timing.v`:

- x and y counters as above, both going to 0 while `reset` is 1
- `de`, `hsync`, `vsync` from x and y

The checker runs two whole frames and compares every output on every clock
with the standard.

## Try it

**Simulate**: when your timing is right, the HDMI Monitor panel shows a
red/green gradient with a white frame around it. If it says "No signal" or
the picture is torn, the sync pulses are in the wrong place or have the
wrong length. The simulator decodes the real HDMI pins, so a picture there
is good evidence a real monitor will show it too. Then **Program** the
board with a monitor plugged into HDMI OUT.
