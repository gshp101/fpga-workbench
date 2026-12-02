`default_nettype none

// Lesson 12: draw a 16x16 sprite, scaled up 4x (so 64x64 screen pixels),
// on top of a background picture.
//
// The sprite's pixels are in sprite.mem, one 2-bit code per pixel, row by
// row from the top-left: code 0 = transparent (show `background`), codes
// 1, 2, 3 = COLOR1, COLOR2, COLOR3.
//
// (sprite_x, sprite_y) is the top-left corner of the 64x64 square. Screen
// pixel (x, y) inside it shows sprite pixel (column (x - sprite_x) / 4,
// row (y - sprite_y) / 4). Outside the square, rgb = background.
module sprite #(
    parameter [23:0] COLOR1 = 24'h000000,   // black
    parameter [23:0] COLOR2 = 24'hFFD000,   // yellow
    parameter [23:0] COLOR3 = 24'hFFFFFF    // white
) (
    input  wire [9:0]  x,
    input  wire [9:0]  y,
    input  wire [9:0]  sprite_x,
    input  wire [9:0]  sprite_y,
    input  wire [23:0] background,
    output reg  [23:0] rgb
);
    // The image: 256 entries of 2 bits, entry number row * 16 + column.
    // $readmemh fills it from the file when the design is built.
    reg [1:0] image [0:255];
    initial $readmemh("sprite.mem", image);

    always @(*) begin
        rgb = background;
        // TODO
    end
endmodule
