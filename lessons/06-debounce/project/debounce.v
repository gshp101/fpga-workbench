`default_nettype none

// Lesson 6: a debouncer for one button.
//
// `out` follows `in`, but only after `in` has kept its new value for
// STABLE_CYCLES clock cycles in a row. Shorter blips (bounces) are ignored.
// `in` comes straight from a pin, so synchronize it first (lesson 5).
module debounce #(
    parameter STABLE_CYCLES = 1_250_000     // 10 ms at 125 MHz
) (
    input  wire clk,
    input  wire in,
    output reg  out = 0
);
    localparam W = $clog2(STABLE_CYCLES + 1);

    reg in_meta = 0, in_sync = 0;   // synchronizer
    reg [W-1:0] stable = 0;         // how long in_sync has differed from out

    // TODO
endmodule
