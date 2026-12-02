`default_nettype none

// Lesson 5: count button presses.
//
//   Each press of BTN0 adds 1 to the number on the LEDs.
//   Each press of BTN1 subtracts 1 (0 - 1 wraps to 15).
//   While BTN3 is held, the number is 0 (a reset button).
//   Holding a button down counts as one press, however long you hold it.
module press_counter (
    input  wire       clk,
    input  wire [3:0] btn,
    output wire [3:0] led
);
    // 1. Synchronizer: two flip-flops between the pins and the logic.
    reg [3:0] btn_meta = 0, btn_sync = 0;
    // TODO

    // 2. Edge detector: remember last cycle's value, find 0 -> 1 changes.
    reg  [3:0] btn_last = 0;
    wire [3:0] pressed = 4'b0000;   // TODO: 1 for one clock cycle per press

    // 3. The counter.
    reg [3:0] count = 0;
    // TODO

    assign led = count;
endmodule
