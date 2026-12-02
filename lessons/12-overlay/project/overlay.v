`default_nettype none

// Lesson 12: your sprite.v bouncing over colour bars.
//
// This is the shape of the HDMI prank: a background picture (here colour
// bars; later, the video coming in on HDMI IN) with something drawn on top
// of it, where you choose.
//
//   BTN0 (hold): pause.   BTN3: back to the start.
//   SW0 on: hide the sprite.
//
//   LD0 blinks: the pixel clock is running.  LD1: the PLL has locked.
module overlay (
    input  wire       clk,              // 125 MHz
    input  wire [3:0] btn,
    input  wire [1:0] sw,
    output wire       hdmi_out_clk_p,
    output wire       hdmi_out_clk_n,
    output wire [2:0] hdmi_out_data_p,
    output wire [2:0] hdmi_out_data_n,
    output wire [3:0] led
);
    wire clk_pixel, clk_bit, locked;
    hdmi_clocks clocks (.clk_125(clk), .clk_pixel(clk_pixel), .clk_bit(clk_bit), .locked(locked));

    reg [3:0] reset_shift = 4'hF;
    always @(posedge clk_pixel or negedge locked)
        if (!locked) reset_shift <= 4'hF;
        else         reset_shift <= {reset_shift[2:0], 1'b0};
    wire reset = reset_shift[3];

    wire [9:0] x, y;
    wire de, hsync, vsync;
    video_timing timing (.clk(clk_pixel), .reset(reset), .x(x), .y(y),
                         .de(de), .hsync(hsync), .vsync(vsync));

    reg [5:0] in_meta = 0, in_sync = 0;
    always @(posedge clk_pixel) begin
        in_meta <= {sw, btn};
        in_sync <= in_meta;
    end

    // The background: the 8 colour bars of hdl/hdmi-colorbars-pynq-z2,
    // 80 pixels each (white, yellow, cyan, green, magenta, red, blue, black).
    wire [23:0] bars =
        (x < 80)  ? 24'hFFFFFF : (x < 160) ? 24'hFFFF00 : (x < 240) ? 24'h00FFFF :
        (x < 320) ? 24'h00FF00 : (x < 400) ? 24'hFF00FF : (x < 480) ? 24'hFF0000 :
        (x < 560) ? 24'h0000FF : 24'h000000;

    // Where the sprite is: lesson 11's bouncer, with a 64-pixel box.
    wire frame = (x == 0) && (y == 480);
    wire [9:0] sx, sy;
    bouncer #(.SIZE(64), .SPEED(3)) bouncer (
        .clk(clk_pixel), .reset(reset | in_sync[3]), .frame(frame), .pause(in_sync[0]),
        .box_x(sx), .box_y(sy));

    // Your module: the sprite over the bars.
    wire [23:0] with_sprite;
    sprite sprite (.x(x), .y(y), .sprite_x(sx), .sprite_y(sy),
                   .background(bars), .rgb(with_sprite));
    wire [23:0] rgb = in_sync[4] ? bars : with_sprite;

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
