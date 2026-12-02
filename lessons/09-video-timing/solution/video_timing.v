`default_nettype none

// Lesson 9: the 640x480 @ 60 Hz video raster.
//
// Each clock is one pixel. x counts 0..799 along a line; y counts lines
// 0..524. de = 1 on the 640x480 visible pixels. hsync and vsync are 0
// during the sync pulses and 1 otherwise. See lesson.md for the picture.
module video_timing (
    input  wire       clk,     // pixel clock
    input  wire       reset,   // while 1: x = 0, y = 0
    output reg  [9:0] x = 0,   // 0..799 (visible: 0..639)
    output reg  [9:0] y = 0,   // 0..524 (visible: 0..479)
    output wire       de,      // 1 = visible pixel
    output wire       hsync,   // 0 during the horizontal sync pulse
    output wire       vsync    // 0 during the vertical sync pulse
);
    localparam H_VISIBLE = 640, H_FRONT = 16, H_SYNC = 96, H_BACK = 48;
    localparam H_TOTAL   = H_VISIBLE + H_FRONT + H_SYNC + H_BACK;   // 800
    localparam V_VISIBLE = 480, V_FRONT = 10, V_SYNC = 2,  V_BACK = 33;
    localparam V_TOTAL   = V_VISIBLE + V_FRONT + V_SYNC + V_BACK;   // 525

    // Two counters, like the hands of a clock: x ticks every pixel, y ticks
    // each time x wraps around.
    always @(posedge clk) begin
        if (reset) begin
            x <= 0;
            y <= 0;
        end else if (x == H_TOTAL - 1) begin
            x <= 0;
            y <= (y == V_TOTAL - 1) ? 10'd0 : y + 1'b1;
        end else begin
            x <= x + 1'b1;
        end
    end

    assign de = (x < H_VISIBLE) && (y < V_VISIBLE);

    // Active-low pulses: 0 inside the sync window, 1 elsewhere.
    assign hsync = ~((x >= H_VISIBLE + H_FRONT) && (x < H_VISIBLE + H_FRONT + H_SYNC));
    assign vsync = ~((y >= V_VISIBLE + V_FRONT) && (y < V_VISIBLE + V_FRONT + V_SYNC));
endmodule
