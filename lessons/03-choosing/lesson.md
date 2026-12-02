# Lesson 3: Choosing

**You'll learn:** how to make a circuit *choose*: the `?:` operator,
`always @(*)` blocks, `if` and `case`, and the one trap that comes with them
(latches).

## The multiplexer

A **multiplexer** ("mux") is a switch with several inputs, one output and a
select signal: the select decides which input reaches the output. It's the
hardware version of `if`. In Verilog the simplest mux is C's ternary:

```verilog
assign y = sel ? a : b;     // sel = 1: y is a, sel = 0: y is b
```

## always @(*): describing logic with statements

For anything bigger than one `?:`, Verilog lets you write `if` and `case`
inside an **always block**:

```verilog
reg [3:0] led;

always @(*) begin
    led = 4'b0000;          // default
    case (sw)
        2'd0: led = 4'b0001;
        2'd1: led = 4'b0010;
        ...
    endcase
    if (btn[0]) led = 4'b1111;
end
```

`@(*)` means "whenever any input changes, work this out again". It looks like
software, and you can read it like software: statements in order, the last
assignment wins. But the synthesis tool doesn't build a little processor to
run it. It works out what `led` ends up as for every possible input and
builds the logic (LUTs and muxes) that gives that answer directly. There is
no "time" inside the block.

Two pieces of jargon:

- A signal assigned in an always block must be declared `reg` (for
  historical reasons; it does **not** make it a register or memory here).
- `2'd3` is a constant: 2 bits, decimal 3. You'll also see `'b` binary and
  `'h` hex.

## The trap: latches

What if some path through the block doesn't assign `led`? Then the circuit
has to *remember* the old value, and the tools build a **latch** for that:
a memory cell controlled by logic instead of a clock. Latches are almost
always a bug and cause glitchy, hard-to-time hardware.

The cure is simple: **assign a default at the top of every `always @(*)`
block**, as the starter file already does. Then every path assigns it.

## Your task

The two switches form a number 0 to 3 (SW1 is the high bit).

- **LEDs:** light only the LED with that number (0 → LD0, 3 → LD3). While
  **BTN0** is held, light all four.
- **LD4** (the RGB LED): 0 → red, 1 → green, 2 → blue, 3 → white.
- **LD5**: off.

Each RGB LED is three separate LEDs (red, green, blue) under one lens; the
port `rgb` has one bit for each: `rgb[0]` is LD4 red, `rgb[1]` LD4 green,
`rgb[2]` LD4 blue, then the same for LD5. Turning on several mixes the
colours.

## Going further

Remove the `color = 3'b000;` default and one `case` branch, then Build. Look
for the word "latch" in the Output.
