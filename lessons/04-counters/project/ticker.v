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

    // TODO: an always @(posedge clk) block that advances both counters

    assign led = count;
endmodule
