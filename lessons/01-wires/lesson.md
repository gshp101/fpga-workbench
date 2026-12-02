# Lesson 1: Wires

**You'll learn:** what a module is, what ports are, and how `assign`
connects things. By the end, the board's switches and buttons light its LEDs.

## Hardware is not a program

In software, lines run one after another. A Verilog design doesn't *run*
at all: it *describes a circuit*, and every part of that circuit works at
the same time, all the time. The tools (yosys, then nextpnr) turn your
description into a configuration for the FPGA's logic blocks and the wires
between them.

So when you read Verilog, think "this is a wiring diagram written as text",
not "these are instructions".

## Modules and ports

A **module** is a box with pins, like a chip on a circuit board:

```verilog
module wires (
    input  wire [1:0] sw,     // 2 wires in:  sw[1], sw[0]
    input  wire [3:0] btn,    // 4 wires in:  btn[3] .. btn[0]
    output wire [3:0] led     // 4 wires out: led[3] .. led[0]
);
    ...
endmodule
```

- `input` / `output` say which way signals flow.
- `[3:0]` makes a **bus**: 4 wires numbered 3 down to 0. `led[2]` is one of
  them; `led` on its own is all four, as a 4-bit number with `led[3]` as the
  most significant bit.
- Each wire is 0 or 1. On the board, 1 means 3.3 V: a lit LED, a pressed
  button, a switch that is on.

The top module's ports reach the outside world through the **constraints
file**, `wires.xdc`. Open it: each line says "port `led[0]` is on pin R14",
and pin R14 is soldered to LD0. The simulator reads the same file, which is
how it knows what to light.

## assign: a permanent connection

```verilog
assign led[0] = sw[0];
```

This is not "copy sw[0] into led[0] now". It means "LD0 is connected to
SW0", for as long as the chip is powered. Flip the switch and the LED
follows within a few nanoseconds. There's nothing to call and no loop to
write.

Two handy ways to build a bus out of pieces:

| Write | Means |
|---|---|
| `btn[3:2]` | a 2-bit slice: BTN3 and BTN2 |
| `{a, b}` | concatenation: `a` in the high bits, `b` in the low bits |
| `4'b0101` | a constant: 4 bits, binary, 0101 |

## Your task

Open `wires.v` and make the LEDs follow the inputs:

| LED | follows |
|---|---|
| LD0 | SW0 |
| LD1 | SW1 |
| LD2 | BTN2 |
| LD3 | BTN3 |

## Try it

1. **Check** runs the checker: it tries all 64 combinations of switches and
   buttons and tells you which ones are wrong.
2. **Simulate** shows the board: click the switches, hold the buttons with
   the mouse.
3. **Program FPGA** builds a bitstream and loads it onto the real board.

## Going further

- What happens if you write `assign led = sw;`? The checker will tell you,
  and the Problems tab has a warning: `sw` is only 2 bits, so Verilog
  fills the top two bits of `led` with 0.
- `default_nettype none` at the top of the file turns a mistyped name
  into an error instead of a silently created new wire. Remove it, misspell
  `sw` as `sww`, and compare what the checker says.
