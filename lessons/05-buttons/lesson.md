# Lesson 5: Buttons

**You'll learn:** how to bring an outside signal safely into your clocked
logic (a **synchronizer**), and how to react once per button press (an
**edge detector**).

## Count presses, not cycles

Suppose you write

```verilog
always @(posedge clk)
    if (btn[0]) count <= count + 1;
```

A press lasts about 100 ms, which is 12.5 million clock cycles, so one press
adds 12.5 million. What you want is to add 1 on the one cycle where the
button *goes* down. That's an **edge detector**: keep last cycle's value in
a register and compare:

```
btn_sync   ___/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\____
btn_last   ____/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\___
pressed    ___/‾\___________________    = btn_sync & ~btn_last
```

## The synchronizer

The button isn't in step with the clock: it can change at any moment,
including right on a clock edge. A flip-flop whose input changes during the
tiny window around the edge can end up **metastable**, its output hovering
between 0 and 1 for a while before falling one way or the other. If that
wobbly signal fans out to several flip-flops, some see 0 and some see 1 and
your logic does impossible things, once in a blue moon.

The standard cure is two flip-flops in a row before anything else looks at
the signal:

```verilog
always @(posedge clk) begin
    btn_meta <= btn;        // may go metastable...
    btn_sync <= btn_meta;   // ...but has a whole cycle to settle first
end
```

Every signal that comes from outside the clock domain (buttons, switches,
and later, other clocks) needs this. It costs two cycles (16 ns) of delay.

The simulator never goes metastable, so the checker can't catch a missing
synchronizer. Put it in anyway; the real chip can tell the difference.

## Your task

| Button | does |
|---|---|
| BTN0 | each press adds 1 to the number on the LEDs |
| BTN1 | each press subtracts 1 (0 − 1 wraps around to 15) |
| BTN3 | while held, the number is 0 |

Holding a button down counts as one press.

## Try it

**Check**, then **Simulate** and click the buttons. Then **Program** the
real board and press BTN0 a few times. You may find that sometimes one press
adds 2 or 3. That isn't your logic: it's the button. Lesson 6 explains.
