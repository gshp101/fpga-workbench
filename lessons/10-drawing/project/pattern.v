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
//
// Colours are 24-bit RRGGBB, like HTML. Only visible pixels (x < 640,
// y < 480) are checked.
module pattern (
    input  wire [9:0]  x,
    input  wire [9:0]  y,
    input  wire [1:0]  sw,
    output reg  [23:0] rgb
);
    always @(*) begin
        rgb = 24'h000000;
        // TODO
    end
endmodule
