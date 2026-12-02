`default_nettype none

// Lesson 10: the colour of each pixel, chosen by the two switches.
//
//   SW = 0: a checkerboard of 32x32-pixel squares, white and black; the
//           top-left square (x 0..31, y 0..31) is white.
//   SW = 1: horizontal stripes 8 lines high, alternating red (FF0000) and
//           blue (0000FF); the top stripe (y 0..7) is red.
//   SW = 2: a yellow (FFFF00) disc of radius 100 centred on (320, 240), on
//           navy (000080). A pixel is in the disc when
//           (x-320)^2 + (y-240)^2 < 100^2.
//   SW = 3: a grey gradient, black at the top: red = green = blue = y / 2.
module pattern (
    input  wire [9:0]  x,
    input  wire [9:0]  y,
    input  wire [1:0]  sw,
    output reg  [23:0] rgb
);
    // Checkerboard: bit 5 of x is the column of 32-pixel squares (even or
    // odd), bit 5 of y the row. Same parity = white.
    wire checker_white = (x[5] == y[5]);

    // Stripes: bit 3 of y flips every 8 lines.
    wire stripe_blue = y[3];

    // Disc. x and y are unsigned 0..1023; x - 320 can be negative, so do
    // the arithmetic in signed 11-bit numbers ({1'b0, x} keeps x positive).
    // The squares are up to 640^2 = 409,600, which needs 19 bits; the sum
    // gets 21 to be safe. Two multipliers: the FPGA has DSP blocks for these.
    wire signed [10:0] dx = $signed({1'b0, x}) - 11'sd320;
    wire signed [10:0] dy = $signed({1'b0, y}) - 11'sd240;
    wire signed [21:0] dist2 = dx * dx + dy * dy;
    wire in_disc = (dist2 < 22'sd10000);

    // Gradient: dividing by 2 is dropping the lowest bit.
    wire [7:0] grey = y[8:1];

    always @(*) begin
        rgb = 24'h000000;
        case (sw)
            2'd0: rgb = checker_white ? 24'hFFFFFF : 24'h000000;
            2'd1: rgb = stripe_blue   ? 24'h0000FF : 24'hFF0000;
            2'd2: rgb = in_disc       ? 24'hFFFF00 : 24'h000080;
            2'd3: rgb = {grey, grey, grey};
        endcase
    end
endmodule
