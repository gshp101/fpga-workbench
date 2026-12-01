`default_nettype none

// =============================================================================
// video_timing: the 640x480 @ 60 Hz raster
// =============================================================================
//
// A video signal is still shaped like an old CRT's electron beam: it paints
// one line left to right, then flies back to the start of the next line, and
// after the last line flies back to the top. The time spent flying back is
// "blanking"; no pixels are shown. The sync pulses, sent during blanking, tell
// the monitor "start a new line" (hsync) and "start a new frame" (vsync).
//
// One line is 800 pixel clocks, though only 640 are visible:
//
//   |<------ 640 visible ------>|<16>|<--96-->|<-48->|
//   |        active video       | FP | hsync  |  BP  |
//                                front   sync   back porch
//                                porch  pulse
//
// One frame is 525 lines, of which 480 are visible:
//   480 visible, 10 front porch, 2 vsync, 33 back porch.
//
// So a frame is 800 x 525 = 420,000 pixel clocks; at 25 MHz that is 59.5
// frames a second. These numbers are the VESA/CEA standard "640x480p60"
// mode, which every HDMI sink must support.
//
// In this mode both sync pulses are "negative": the signal sits at 1 and
// drops to 0 for the pulse.
//
// Counting from 0, so the visible area is x 0..639, y 0..479, and (0,0) is
// the top-left pixel.
// =============================================================================
module video_timing (
    input  wire       clk,     // pixel clock
    input  wire       reset,
    output reg  [9:0] x,       // 0..799 (visible: 0..639)
    output reg  [9:0] y,       // 0..524 (visible: 0..479)
    output wire       de,      // "data enable": 1 while x,y is a visible pixel
    output wire       hsync,
    output wire       vsync
);
    // Horizontal timing, in pixels
    localparam H_VISIBLE = 640;
    localparam H_FRONT   = 16;
    localparam H_SYNC    = 96;
    localparam H_BACK    = 48;
    localparam H_TOTAL   = H_VISIBLE + H_FRONT + H_SYNC + H_BACK;   // 800

    // Vertical timing, in lines
    localparam V_VISIBLE = 480;
    localparam V_FRONT   = 10;
    localparam V_SYNC    = 2;
    localparam V_BACK    = 33;
    localparam V_TOTAL   = V_VISIBLE + V_FRONT + V_SYNC + V_BACK;   // 525

    // Two counters, like the hands of a clock: x ticks every pixel, and y
    // ticks each time x wraps around.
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

    assign de    = (x < H_VISIBLE) && (y < V_VISIBLE);

    // Active-low pulses: 0 inside the sync window, 1 elsewhere.
    assign hsync = ~((x >= H_VISIBLE + H_FRONT) && (x < H_VISIBLE + H_FRONT + H_SYNC));
    assign vsync = ~((y >= V_VISIBLE + V_FRONT) && (y < V_VISIBLE + V_FRONT + V_SYNC));
endmodule
