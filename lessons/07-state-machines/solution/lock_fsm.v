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
    localparam GOT0 = 3'd0,     // nothing right yet
               GOT1 = 3'd1,     // BTN0 was right
               GOT2 = 3'd2,     // ... then BTN2
               GOT3 = 3'd3,     // ... then BTN1
               OPEN = 3'd4;     // ... then BTN3: open!

    reg [2:0] state = GOT0;

    // Next state. In every state: no press -> stay, right press -> next
    // state, any other press -> start again.
    //
    //   GOT0 --BTN0--> GOT1 --BTN2--> GOT2 --BTN1--> GOT3 --BTN3--> OPEN
    //     ^              |              |              |              |
    //     +---- any other button -------+--------------+-- any button-+
    always @(posedge clk) begin
        case (state)
            GOT0: if (press == 4'b0001) state <= GOT1;
            GOT1: if (press == 4'b0100) state <= GOT2;
                  else if (press != 0)  state <= GOT0;
            GOT2: if (press == 4'b0010) state <= GOT3;
                  else if (press != 0)  state <= GOT0;
            GOT3: if (press == 4'b1000) state <= OPEN;
                  else if (press != 0)  state <= GOT0;
            OPEN: if (press != 0)       state <= GOT0;
            default:                    state <= GOT0;   // the 3 unused codes
        endcase
    end

    // Outputs depend only on the state (a "Moore" machine).
    always @(*) begin
        led = 4'b0000;
        case (state)
            GOT1: led = 4'b0001;
            GOT2: led = 4'b0011;
            GOT3: led = 4'b0111;
            OPEN: led = 4'b1111;
            default: led = 4'b0000;
        endcase
    end
    assign unlocked = (state == OPEN);
endmodule
