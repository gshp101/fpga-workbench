# Lesson 2: Logic gates

**You'll learn:** the bitwise operators, reduction operators, and replication,
and that each one becomes a tiny piece of hardware.

## Gates

Every digital circuit is built from a handful of operations on single bits:

| Gate | Verilog | is 1 when |
|---|---|---|
| NOT | `~a` | a is 0 |
| AND | `a & b` | both are 1 |
| OR | `a \| b` | either is 1 |
| XOR | `a ^ b` | exactly one is 1 (they differ) |

They look like C's bitwise operators, and on a bus they work the same way,
bit by bit: `4'b1100 & 4'b1010` is `4'b1000`.

There are also C-style **logical** operators, `!`, `&&`, `||`, which treat a
whole bus as a single true/false value. On single bits the two kinds give
the same answer; on buses, use the bitwise ones unless you mean "is any bit
set?".

## Where do the gates go?

An FPGA doesn't contain AND and OR gates as such. It contains thousands of
**LUTs** (look-up tables). A LUT6 is a tiny 64-entry memory with 6 address
inputs: any function of up to 6 bits is "store the truth table, look up the
answer". The synthesis tool works out the truth table of your expression and
fills a LUT with it. So `led[3]`, `led[2]` and so on each become one LUT.

## Two more operators

**Reduction**: put `&`, `|` or `^` in front of a bus, with nothing on the
left, and it combines all the bits of that one bus:

```verilog
&btn     // btn[3] & btn[2] & btn[1] & btn[0]: all pressed
|btn     // any button pressed
^btn     // an odd number pressed (parity)
```

**Replication**: `{4{x}}` is `{x, x, x, x}`. Useful for turning one control
bit into a mask as wide as a bus.

## Your task

| LED | lights when |
|---|---|
| LD0 | BTN0 **and** BTN1 are pressed |
| LD1 | BTN0 **or** BTN1 is pressed |
| LD2 | exactly one of BTN0, BTN1 is pressed (**xor**) |
| LD3 | all four buttons are pressed |

And while **SW0** is on, all four LEDs show the opposite (inverted) value.

## Try it

**Check**, then **Simulate**. On the simulated board, right-click a button to
keep it pressed, so you can hold all four at once.
