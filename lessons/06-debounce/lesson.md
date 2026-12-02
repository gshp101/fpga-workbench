# Lesson 6: Debouncing

**You'll learn:** why one press of a real button looks like many, how to
filter that out, and how to package the fix as a module you reuse.

## Buttons bounce

A push button is two bits of metal snapping together. They don't make
contact once: they hit, spring apart, hit again, a few times over a
millisecond or so, before settling. To a chip that samples 125 million
times a second, one press looks like this:

```
finger:  ________/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\_____
pin:     ________/‾\_/‾‾\/‾\__/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\/‾\_
                 |<-- ~1 ms -->|
```

Lesson 5's edge detector sees every one of those rising edges as a press.

## The fix: wait until it's stable

A **debouncer** only believes a new value once it has stayed the same for a
while, say 10 ms (1.25 million cycles). Any blip shorter than that is
ignored:

```
in_sync: ________/‾\_/‾‾\/‾\__/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾
stable:  0000000012010120120012345678 ...  STABLE-1 0 0 0 0
out:     ______________________________________/‾‾‾‾‾‾‾‾‾‾
```

`stable` counts how many cycles in a row the input has disagreed with the
output. Whenever they agree again, it goes back to 0. When it reaches
`STABLE_CYCLES`, the output takes the new value. Pressing and releasing
both get the same treatment.

10 ms of delay is far too short for a person to notice, and much longer
than any bounce.

## Modules inside modules

Your debouncer is a module with one input and one output. The top module,
`debounced_counter.v` (already written), uses four copies of it:

```verilog
debounce #(.STABLE_CYCLES(DEBOUNCE_CYCLES)) db (
    .clk(clk), .in(btn[i]), .out(btn_clean[i]));
```

That's an **instance**: `debounce` is the module, `db` the instance's name,
`#(...)` sets its parameters and `.port(signal)` connects each port. Each
instance is its own separate piece of hardware, like placing another chip on
a board. Unlike a function call, nothing is shared between them.

## Your task

Write `debounce.v`: `out` follows `in`, but only after `in` has kept its new
value for `STABLE_CYCLES` clock cycles in a row. Start with a synchronizer,
since `in` comes straight from a pin.

The checker uses `STABLE_CYCLES = 16` and checks that:

- a clean change reaches `out` after about 16 cycles (not instantly)
- blips shorter than that never reach `out`
- a bouncy press changes `out` exactly once
- the whole press counter counts bouncy presses once each

## Try it

The simulated buttons don't bounce, so the simulator behaves the same as
lesson 5. The real board is the test: **Program** it and press BTN0 twenty
times. Every press should add exactly one.
