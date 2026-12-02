`default_nettype none

// Lesson 10: your pattern.v on HDMI OUT. The switches choose the picture.
//
//   LD0 blinks: the pixel clock is running.  LD1: the PLL has locked.
module drawing (
    input  wire       clk,              // 125 MHz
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

    // The switches come from outside the pixel clock domain: synchronize.
    reg [1:0] sw_meta = 0, sw_sync = 0;
    always @(posedge clk_pixel) begin
        sw_meta <= sw;
        sw_sync <= sw_meta;
    end

    // Your module.
    wire [23:0] rgb;
    pattern pattern (.x(x), .y(y), .sw(sw_sync), .rgb(rgb));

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
