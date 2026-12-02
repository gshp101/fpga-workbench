# Lesson 4: Clocks and counters

**You'll learn:** how a circuit remembers things (flip-flops), the clock,
`always @(posedge clk)` and `<=`, and how to count time exactly.

## Memory needs a clock

Lessons 1 to 3 were **combinational**: the outputs depend only on the inputs
right now. To blink an LED the circuit has to *remember* something (how long
it's been), and memory in an FPGA is the **flip-flop**: a 1-bit cell that,
on each rising edge of its clock, copies its input to its output and then
holds that value until the next edge.

The PYNQ-Z2 has a 125 MHz oscillator on pin H16: the clock rises every 8 ns.
Every flip-flop in your design ticks on that same edge.

## always @(posedge clk)

```verilog
reg [3:0] count = 0;          // 4 flip-flops, starting at 0

always @(posedge clk)
    count <= count + 1;
```

Read it as: "at every rising clock edge, `count` becomes `count + 1`". The
`+ 1` is an adder made of LUTs, always computing `count + 1`; the flip-flops
just take the answer at each edge.

**`<=` (non-blocking)** is the assignment for clocked blocks. Everything on
the right-hand sides is read *before* the edge, then all the registers
update together. So

```verilog
always @(posedge clk) begin
    a <= b;
    b <= a;
end
```

swaps `a` and `b` every clock, which `=` wouldn't. The rule of thumb: `<=`
in `always @(posedge clk)`, `=` in `always @(*)`.

The `= 0` on the declaration is the value the flip-flops have when the FPGA
is configured. (Lesson 5 adds a reset you can press.)

## Counting time exactly

`blinky` (in `hdl/`) used bit 24 of a free-running counter: it flips every
2^24 cycles = 0.134 s. Easy, but you only get powers of two. For an exact
time, count to a number and start again:

```
cycles:  0, 1, 2, ..., TICKS-1, 0, 1, ...
                              ^ here, do something
```

For 0.25 s at 125 MHz that's TICKS = 31,250,000 cycles, which needs a
25-bit counter. `$clog2(TICKS)` works out the width for you.

## Parameters

```verilog
module ticker #(parameter CLK_HZ = 125_000_000) (...);
```

A **parameter** is a constant that whoever instantiates the module can
change, like a constructor argument fixed at build time. The checker builds
your ticker with `CLK_HZ = 40`, so a quarter second is 10 cycles and the test
takes microseconds instead of seconds. Every counter in these lessons is
written in terms of a parameter for that reason. `localparam` is a constant
nobody can override.

## Your task

`led` shows a number that starts at 0 and goes up by 1 every 0.25 s
(`TICKS` clock cycles), wrapping from 15 to 0.

## Try it

**Check**, then **Simulate**: the simulator runs at roughly 1/10 of real
speed, so the count goes up about every 2.5 s. **Record** a short waveform
and look at `cycles` and `count` in the viewer (zoom in with ⌘ + wheel to
see single clock edges). On the real board, LD0 blinks exactly twice a
second; check it against a stopwatch.
