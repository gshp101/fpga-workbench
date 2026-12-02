# Lesson 10: Drawing

**You'll learn:** to think of a picture as a function from (x, y) to a
colour, and how that function becomes logic: bit tricks, comparisons,
multipliers.

## No frame buffer

A graphics program usually draws into a frame buffer, an array of pixels in
memory, and the screen is refreshed from it. A full 640 × 480 × 24-bit frame
is 900 KB; this FPGA has 630 KB of block RAM in total. So the video lessons
work the other way round: there is no picture anywhere. For each pixel, at
the moment it is sent, a circuit works out its colour from its coordinates.

```verilog
module pattern (input [9:0] x, input [9:0] y, ..., output reg [23:0] rgb);
```

It's a shader, if you've written one: a pure function of the pixel position,
evaluated 25 million times a second. The difference is that it has to finish
in one pixel clock (40 ns), because a new pixel arrives every clock.

## Cheap and expensive arithmetic

In hardware, the cost of an operation is the circuit it needs:

| Operation | Cost |
|---|---|
| `x[5]`, `y[8:1]` | free: it's just choosing wires. `y[8:1]` is y / 2, `x[9:5]` is x / 32 |
| `==`, `<`, `+`, `-` | small: a chain of LUTs |
| `*` | a DSP block (the chip has 220 of them) |
| `/`, `%` by anything but a power of 2 | large and slow; avoid |

So pick sizes that are powers of two where you can: 32-pixel squares, 8-line
stripes.

## Signed numbers

`x` and `y` are unsigned, but `x - 320` can be negative. Verilog does
arithmetic in the width and signedness of its operands, so make them signed
and wide enough:

```verilog
wire signed [10:0] dx = $signed({1'b0, x}) - 11'sd320;
```

`{1'b0, x}` adds a 0 on top so x stays positive, `$signed` makes it signed,
and 11 bits hold -320 to 703. `dx * dx` is up to 409,600, which needs 19
bits.

## Your task

`pattern.v` returns the colour of pixel (x, y). The switches pick the
picture:

| SW1 SW0 | picture |
|---|---|
| 0 0 | checkerboard of 32×32 squares, white and black; top-left square white |
| 0 1 | horizontal stripes 8 lines high, red (`FF0000`) and blue (`0000FF`), red at the top |
| 1 0 | a yellow (`FFFF00`) disc of radius 100 centred at (320, 240) on navy (`000080`) |
| 1 1 | a grey gradient, black at the top: red = green = blue = y / 2 |

The checker compares all 307,200 visible pixels of each picture.

## Try it

**Simulate** and flip the switches; the simulated monitor shows a new
picture about once a second. Then add a fifth picture of your own: there are
no more switch positions, so use a button.
