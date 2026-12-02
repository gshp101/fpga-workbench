`default_nettype none

// Lesson 7: the combination lock's state machine.
//
// The code is: BTN0, BTN2, BTN1, BTN3 (one press each, in that order).
//
//   - The right button moves on to the next step.
//   - Any wrong button sends you back to the start.
//   - After the 4th right button the lock is open.
//   - When open, any button locks it again (back to the start).
//
// The LEDs show how far you've got: 0000, 0001, 0011, 0111, open = 1111.
//
// `press` comes from buttons.v: press[i] is 1 for exactly one clock cycle
// each time button i is pressed (already debounced).
module lock_fsm (
    input  wire       clk,
    input  wire [3:0] press,
    output reg  [3:0] led,
    output wire       unlocked
);
    // The states. localparams give them names; the numbers don't matter.
    localparam GOT0 = 3'd0,     // nothing right yet
               GOT1 = 3'd1,     // BTN0 was right
               GOT2 = 3'd2,     // ... then BTN2
               GOT3 = 3'd3,     // ... then BTN1
               OPEN = 3'd4;     // ... then BTN3: open!

    reg [2:0] state = GOT0;

    // Next state
    always @(posedge clk) begin
        case (state)
            // TODO: one branch per state
            default: state <= GOT0;
        endcase
    end

    // Outputs
    always @(*) begin
        led = 4'b0000;
        // TODO
    end
    assign unlocked = 1'b0;     // TODO
endmodule
