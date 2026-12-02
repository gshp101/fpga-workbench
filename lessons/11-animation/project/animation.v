`default_nettype none

// Lesson 11: your bouncer.v moving a box over a background.
//
//   BTN0 (hold): pause.   BTN3: back to the start.
//   SW0 on: draw a 32-pixel grid in the background, so you can see the
//   box's steps.
//
//   LD0 blinks: the pixel clock is running.  LD1: the PLL has locked.
//   LD2: the box is moving left.  LD3: the box is moving up.
module animation (
    input  wire       clk,              // 125 MHz
    input  wire [3:0] btn,
    input  wire [1:0] sw,
    output wire       hdmi_out_clk_p,
    output wire       hdmi_out_clk_n,
    output wire [2:0] hdmi_out_data_p,
    output wire [2:0] hdmi_out_data_n,
    output wire [3:0] led
);
    localparam SIZE = 32;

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

    // Buttons and switches, synchronized to the pixel clock.
    reg [5:0] in_meta = 0, in_sync = 0;
    always @(posedge clk_pixel) begin
        in_meta <= {sw, btn};
        in_sync <= in_meta;
    end
    wire pause   = in_sync[0];
    wire restart = in_sync[3];
    wire grid_on = in_sync[4];

    // One pulse per frame, at the first line after the visible area: the
    // picture has just been sent, so moving the box now can't tear it.
    wire frame = (x == 0) && (y == 480);

    // Your module.
    wire [9:0] box_x, box_y;
    bouncer #(.SIZE(SIZE)) bouncer (
        .clk(clk_pixel), .reset(reset | restart), .frame(frame), .pause(pause),
        .box_x(box_x), .box_y(box_y));

    // The picture: the box in orange, over dark blue or a grid.
    wire in_box = (x >= box_x) && (x < box_x + SIZE) && (y >= box_y) && (y < box_y + SIZE);
    wire grid   = grid_on && (x[4:0] == 0 || y[4:0] == 0);
    wire [23:0] rgb = in_box ? 24'hFF8000 : grid ? 24'h404060 : 24'h101030;

    hdmi_out out (
        .clk_pixel(clk_pixel), .clk_bit(clk_bit), .reset(reset),
        .rgb(rgb), .de(de), .hsync(hsync), .vsync(vsync),
        .hdmi_out_clk_p(hdmi_out_clk_p), .hdmi_out_clk_n(hdmi_out_clk_n),
        .hdmi_out_data_p(hdmi_out_data_p), .hdmi_out_data_n(hdmi_out_data_n));

    // Which way is it going? Watch the position change between frames.
    reg [9:0] last_x = 0, last_y = 0;
    reg left = 0, up = 0;
    always @(posedge clk_pixel)
        if (frame) begin
            last_x <= box_x;
            last_y <= box_y;
            if (box_x != last_x) left <= box_x < last_x;
            if (box_y != last_y) up   <= box_y < last_y;
        end

    reg [24:0] heartbeat = 0;
    always @(posedge clk_pixel)
        heartbeat <= heartbeat + 1'b1;
    assign led = {up, left, locked, heartbeat[24]};
endmodule
