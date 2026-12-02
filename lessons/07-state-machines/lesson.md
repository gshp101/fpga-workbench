# Lesson 7: State machines

**You'll learn:** the finite state machine (FSM), the most common pattern in
digital design. Anything that follows steps (a protocol, a menu, a video
pipeline's "which line am I on") is one.

## States and transitions

A state machine is a register holding "where we are", plus rules for where
to go next. For a combination lock with the code BTN0, BTN2, BTN1, BTN3:

```
        BTN0         BTN2         BTN1         BTN3
 GOT0 -------> GOT1 -------> GOT2 -------> GOT3 -------> OPEN
  ^             |             |             |             |
  +---- any other button -----+-------------+             |
  +------------------------------- any button ------------+
```

In Verilog, the state is a register, and a `case` in a clocked block says
where each state goes:

```verilog
localparam GOT0 = 3'd0, GOT1 = 3'd1, ...;
reg [2:0] state = GOT0;

always @(posedge clk)
    case (state)
        GOT0: if (press == 4'b0001) state <= GOT1;
        GOT1: if (press == 4'b0100) state <= GOT2;
              else if (press != 0)  state <= GOT0;
        ...
    endcase
```

If you've written a parser or a protocol handler with
`switch (state) { case ...: state = ...; }`, it's exactly that. The
difference is that it runs every clock cycle, so "no button this cycle,
stay where you are" must be part of every state. (That's why each state
checks `press != 0` before going back to the start.)

## Outputs

The LEDs depend only on the state, so they come from a separate
combinational block:

```verilog
always @(*) begin
    led = 4'b0000;
    case (state)
        GOT1: led = 4'b0001;
        ...
    endcase
end
```

This kind, where the outputs depend only on the state, is a **Moore**
machine. When the outputs also depend on the inputs, it's a **Mealy**
machine. Moore is easier to get right, so start with that.

## Your task

Finish `lock_fsm.v`:

- The code is **BTN0, BTN2, BTN1, BTN3**.
- The right button moves to the next step. Any other button goes back to
  the start.
- After the fourth right button the lock is open: all four LEDs lit,
  `unlocked` = 1.
- When open, any button locks it again.
- The LEDs show how far you've got: 0000, 0001, 0011, 0111, then 1111.

`press` comes from `buttons.v` (lessons 5 and 6 combined): `press[i]` is 1
for exactly one clock cycle per press of button i. `combo_lock.v` connects
everything to the board and makes LD4 red while locked and green when open.

## Try it

**Check** sends the right code, many wrong ones and 300 random presses, and
compares your lock with its own. Then **Simulate** and open it yourself. Can
you change the code to five buttons?
