`default_nettype none

// Lesson 8: a PWM generator.
//
// `out` is high for `duty` clock cycles out of every 2^WIDTH (256 for the
// default WIDTH of 8), so its average level is duty / 256:
//   duty = 0   -> always off
//   duty = 64  -> on a quarter of the time
//   duty = 255 -> on 255 cycles out of 256
module pwm #(
    parameter WIDTH = 8
) (
    input  wire             clk,
    input  wire [WIDTH-1:0] duty,
    output reg              out = 0
);
    reg [WIDTH-1:0] counter = 0;

    // TODO
endmodule
