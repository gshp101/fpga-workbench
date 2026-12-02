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
    // $readmemh fills it from the file when the design is built. It's only
    // 512 bits, so the tools make it out of LUTs (a "distributed ROM").
    reg [1:0] image [0:255];
    initial $readmemh("sprite.mem", image);

    // Inside the 64x64 square? (10-bit values, so sprite_x + 64 can't
    // overflow as long as the sprite stays on the 640-pixel screen.) It's
    // not called `inside` because that is a SystemVerilog keyword, and the
    // simulator reads .v files as SystemVerilog.
    wire in_square = (x >= sprite_x) && (x < sprite_x + 10'd64) &&
                     (y >= sprite_y) && (y < sprite_y + 10'd64);

    // Offset into the square, 0..63 when inside it. Dividing by 4 (the scale)
    // is dropping 2 bits, and row * 16 + column is putting the two 4-bit
    // numbers side by side.
    wire [9:0] dx = x - sprite_x;
    wire [9:0] dy = y - sprite_y;
    wire [3:0] col = dx[5:2];
    wire [3:0] row = dy[5:2];
    wire [1:0] code = image[{row, col}];

    always @(*) begin
        rgb = background;
        if (in_square)
            case (code)
                2'd1: rgb = COLOR1;
                2'd2: rgb = COLOR2;
                2'd3: rgb = COLOR3;
                default: rgb = background;      // 0: transparent
            endcase
    end
endmodule
