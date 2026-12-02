`default_nettype none

// Lesson 9: a test picture using your video_timing.v.
//
// The picture: red grows from left to right, green from top to bottom,
// with a white 1-pixel frame around the edge. If the timing is right you
// see a smooth red/green/yellow gradient with all four edges of the frame.
//
//   LD0 blinks: the pixel clock is running.  LD1: the PLL has locked.
module timing_test (
    input  wire       clk,              // 125 MHz
    output wire       hdmi_out_clk_p,
    output wire       hdmi_out_clk_n,
    output wire [2:0] hdmi_out_data_p,
    output wire [2:0] hdmi_out_data_n,
    output wire [3:0] led
);
    // Clocks: 25 MHz pixel clock and 125 MHz bit clock (hdmi_clocks.v).
    wire clk_pixel, clk_bit, locked;
    hdmi_clocks clocks (.clk_125(clk), .clk_pixel(clk_pixel), .clk_bit(clk_bit), .locked(locked));

    // Hold everything in reset until the PLL is locked (see
    // hdl/hdmi-colorbars-pynq-z2/hdmi_colorbars.v for why it's done this way).
    reg [3:0] reset_shift = 4'hF;
    always @(posedge clk_pixel or negedge locked)
        if (!locked) reset_shift <= 4'hF;
        else         reset_shift <= {reset_shift[2:0], 1'b0};
    wire reset = reset_shift[3];

    // Your module.
    wire [9:0] x, y;
    wire de, hsync, vsync;
    video_timing timing (.clk(clk_pixel), .reset(reset), .x(x), .y(y),
                         .de(de), .hsync(hsync), .vsync(vsync));

    // The picture. x and y are visible coordinates whenever de is 1.
    wire border = (x == 0) || (x == 639) || (y == 0) || (y == 479);
    wire [23:0] rgb = border ? 24'hFFFFFF : {x[9:2], y[8:1], 8'h20};

    hdmi_out out (
        .clk_pixel(clk_pixel), .clk_bit(clk_bit), .reset(reset),
        .rgb(rgb), .de(de), .hsync(hsync), .vsync(vsync),
        .hdmi_out_clk_p(hdmi_out_clk_p), .hdmi_out_clk_n(hdmi_out_clk_n),
        .hdmi_out_data_p(hdmi_out_data_p), .hdmi_out_data_n(hdmi_out_data_n));

    reg [24:0] heartbeat = 0;
    always @(posedge clk_pixel)
        heartbeat <= heartbeat + 1'b1;
    assign led = {2'b00, locked, heartbeat[24]};
endmodule
