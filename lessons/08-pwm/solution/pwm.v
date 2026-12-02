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

    // counter:  0 1 2 3 4 5 ... 255 0 1 2 ...
    // duty = 3: 1 1 1 0 0 0 ...  0  1 1 1 ...
    always @(posedge clk) begin
        counter <= counter + 1'b1;          // wraps from 2^WIDTH-1 to 0
        out     <= (counter < duty);        // a register, so `out` never glitches
    end
endmodule
