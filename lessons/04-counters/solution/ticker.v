`default_nettype none

// Lesson 4: a counter that ticks exactly 4 times a second.
//
// led shows a 4-bit binary number that starts at 0 and goes up by 1 every
// 0.25 s (after 15 it wraps to 0), so LD0 blinks twice a second.
module ticker #(
    parameter CLK_HZ = 125_000_000      // the board's clock; the checker uses a smaller one
) (
    input  wire       clk,
    output wire [3:0] led
);
    localparam TICKS = CLK_HZ / 4;              // clock cycles in 0.25 s
    localparam W     = $clog2(TICKS);           // bits needed to count to TICKS-1

    reg [W-1:0] cycles = 0;    // counts clock cycles: 0 .. TICKS-1
    reg [3:0]   count  = 0;    // what the LEDs show

    // On every rising edge of the clock, both registers take their new
    // values at the same instant. Inside this block, `cycles` and `count`
    // always mean the values from *before* the edge, whatever order the
    // lines are in: that's what <= (non-blocking assignment) means.
    always @(posedge clk) begin
        if (cycles == TICKS - 1) begin
            cycles <= 0;
            count  <= count + 1'b1;     // 4 bits: 15 + 1 wraps to 0
        end else begin
            cycles <= cycles + 1'b1;
        end
    end

    assign led = count;
endmodule
