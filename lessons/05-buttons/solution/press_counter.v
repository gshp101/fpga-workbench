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
    // 1. Synchronizer. The buttons change whenever a finger says so, not in
    // step with clk. A flip-flop whose input changes right at the clock
    // edge can go "metastable" (neither 0 nor 1 for a while). The second
    // flip-flop gives it a whole clock cycle to settle, so btn_sync is clean.
    reg [3:0] btn_meta = 0, btn_sync = 0;
    always @(posedge clk) begin
        btn_meta <= btn;
        btn_sync <= btn_meta;
    end

    // 2. Edge detector: pressed[i] is 1 for exactly one clock cycle, the
    // first cycle in which button i reads as down.
    reg [3:0] btn_last = 0;
    always @(posedge clk)
        btn_last <= btn_sync;
    wire [3:0] pressed = btn_sync & ~btn_last;

    // 3. The counter. The reset button is tested first, so it wins.
    reg [3:0] count = 0;
    always @(posedge clk) begin
        if (btn_sync[3])
            count <= 4'd0;
        else if (pressed[0])
            count <= count + 1'b1;
        else if (pressed[1])
            count <= count - 1'b1;
    end

    assign led = count;
endmodule
