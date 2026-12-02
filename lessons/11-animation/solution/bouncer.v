`default_nettype none

// Lesson 11: the position of a box that bounces around the screen.
//
// box_x, box_y is the box's top-left corner. The box is SIZE x SIZE pixels
// and always stays fully on the screen: 0 <= box_x <= MAX_X, 0 <= box_y <= MAX_Y.
//
//   reset = 1: the box goes to (START_X, START_Y), moving right and down.
//   On each clock where frame = 1 and pause = 0, it moves SPEED pixels in
//   x and SPEED pixels in y. For x (y works the same way, with MAX_Y):
//     moving right: if box_x + SPEED >= MAX_X, box_x becomes MAX_X and it
//                   turns to move left; otherwise box_x goes up by SPEED.
//     moving left:  if box_x <= SPEED, box_x becomes 0 and it turns to move
//                   right; otherwise box_x goes down by SPEED.
//   At all other times, nothing changes.
module bouncer #(
    parameter SIZE     = 32,
    parameter SPEED    = 2,
    parameter START_X  = 100,
    parameter START_Y  = 50,
    parameter SCREEN_W = 640,
    parameter SCREEN_H = 480
) (
    input  wire       clk,
    input  wire       reset,
    input  wire       frame,      // 1 for one clock at the start of each frame
    input  wire       pause,
    output reg  [9:0] box_x = START_X,
    output reg  [9:0] box_y = START_Y
);
    localparam MAX_X = SCREEN_W - SIZE;
    localparam MAX_Y = SCREEN_H - SIZE;

    reg right = 1;      // 1 = moving right, 0 = moving left
    reg down  = 1;      // 1 = moving down,  0 = moving up

    always @(posedge clk) begin
        if (reset) begin
            box_x <= START_X;
            box_y <= START_Y;
            right <= 1;
            down  <= 1;
        end else if (frame && !pause) begin
            // Horizontal. Clamping to the edge (instead of just reversing)
            // keeps the box on screen whatever SPEED and START_X are.
            if (right) begin
                if (box_x + SPEED >= MAX_X) begin box_x <= MAX_X; right <= 0; end
                else                              box_x <= box_x + SPEED;
            end else begin
                if (box_x <= SPEED)         begin box_x <= 0;     right <= 1; end
                else                              box_x <= box_x - SPEED;
            end
            // Vertical: the same with y.
            if (down) begin
                if (box_y + SPEED >= MAX_Y) begin box_y <= MAX_Y; down <= 0; end
                else                              box_y <= box_y + SPEED;
            end else begin
                if (box_y <= SPEED)         begin box_y <= 0;     down <= 1; end
                else                              box_y <= box_y - SPEED;
            end
        end
    end
endmodule
