# Lesson 12: Overlay

**You'll learn:** to store a small picture in the FPGA (a ROM), scale it up,
and draw it over another picture with transparent pixels. That is the
heart of the HDMI prank: a background (later, the video arriving on HDMI IN)
with your picture laid on top.

## A sprite in a ROM

A **sprite** is a small image drawn at a position you choose. Ours is 16 × 16
pixels, 2 bits each, in the text file `sprite.mem`:

```
0 0 0 0 0 1 1 1 1 1 1 0 0 0 0 0
0 0 0 1 1 2 2 2 2 2 2 1 1 0 0 0
...
```

Each digit is a **palette** code: 0 means transparent, and 1, 2, 3 pick one
of three colours (the `COLOR1..3` parameters). Storing codes instead of
24-bit colours makes the image 12 times smaller.

In Verilog the image is an array, filled from the file when the design is
built:

```verilog
reg [1:0] image [0:255];             // 256 entries of 2 bits
initial $readmemh("sprite.mem", image);
...
wire [1:0] code = image[index];
```

`initial` normally means "simulation only", but synthesis tools understand
this one: the array becomes a read-only memory (ROM) with that content.
At 512 bits it fits in a few LUTs. A bigger image would go in block RAM,
which needs a clock to read; that's a step for later.

## Scaling and indexing

Drawn one screen pixel per image pixel, the sprite would be tiny. Scale it
by 4: each image pixel covers 4 × 4 screen pixels, so the sprite is 64 × 64
on screen. For a screen pixel inside the square:

```
dx = x - sprite_x            0..63
column = dx / 4              0..15    -> dx[5:2]
row    = dy / 4              0..15    -> dy[5:2]
index  = row * 16 + column            -> {row, column}
```

Every one of those is free: subtraction aside, they're just picking wires.
Powers of two again.

## Layers

The output is the sprite where it's opaque, and the background everywhere
else:

```
rgb = (inside the square && code != 0) ? palette[code] : background
```

Stack more of these, each taking the previous one's output as its
background, and you have layers, like in a drawing program.

## Your task

Write `sprite.v`. Outside the 64 × 64 square, or where the code is 0,
`rgb = background`. Elsewhere it's `COLOR1`, `COLOR2` or `COLOR3`.

The checker draws the sprite at four places, including touching the
corners of the screen, over a background with a different colour at every
pixel, and compares all 307,200 pixels each time.

## Try it

**Simulate**: the sprite bounces over the colour bars (lesson 11's bouncer
moves it). Then edit `sprite.mem` and draw your own picture; **Check** again,
since the checker reads your file too. **Program** the board with a monitor
on HDMI OUT.

## What's next

You can now generate video, animate it, and lay pictures over it. The next
step towards the prank is **HDMI input**: receiving a video signal on HDMI
IN, recovering its pixel clock, and decoding its TMDS symbols back into x,
y and colours (the reverse of lesson 9 and `hdmi_out.v`). Then the
background in this lesson becomes the incoming video, and `sprite.v` works
unchanged.
