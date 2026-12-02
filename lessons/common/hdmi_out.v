`default_nettype none

// =============================================================================
// hdmi_out: pixels in, HDMI (DVI) signals out
// =============================================================================
//
// The last two stages of hdl/hdmi-colorbars-pynq-z2, packaged so the video
// lessons only have to say what colour each pixel is:
//
//   rgb, de, hsync, vsync --> 3x tmds_encoder --> 4x tmds_serializer --> pins
//
// Read hdl/hdmi-colorbars-pynq-z2/tmds_encoder.v and tmds_serializer.v for
// how those work. All inputs are sampled on clk_pixel and must describe the
// same pixel (so if you delay the colour by a clock, delay de/hsync/vsync
// by the same clock).
// =============================================================================
module hdmi_out (
    input  wire        clk_pixel,     // 25 MHz
    input  wire        clk_bit,       // 125 MHz, from the same PLL
    input  wire        reset,         // synchronous to clk_pixel
    input  wire [23:0] rgb,           // the pixel's colour, RRGGBB
    input  wire        de,            // 1 = visible pixel
    input  wire        hsync,
    input  wire        vsync,

    output wire        hdmi_out_clk_p,
    output wire        hdmi_out_clk_n,
    output wire [2:0]  hdmi_out_data_p,   // [0] blue, [1] green, [2] red
    output wire [2:0]  hdmi_out_data_n
);
    wire [9:0] tmds_red, tmds_green, tmds_blue;

    // Blue also carries the sync signals during blanking.
    tmds_encoder enc_blue (
        .clk(clk_pixel), .reset(reset),
        .data(rgb[7:0]),   .de(de), .ctrl({vsync, hsync}), .tmds(tmds_blue));
    tmds_encoder enc_green (
        .clk(clk_pixel), .reset(reset),
        .data(rgb[15:8]),  .de(de), .ctrl(2'b00),          .tmds(tmds_green));
    tmds_encoder enc_red (
        .clk(clk_pixel), .reset(reset),
        .data(rgb[23:16]), .de(de), .ctrl(2'b00),          .tmds(tmds_red));

    tmds_serializer ser_blue (
        .clk_pixel(clk_pixel), .clk_bit(clk_bit), .reset(reset),
        .data(tmds_blue),  .out_p(hdmi_out_data_p[0]), .out_n(hdmi_out_data_n[0]));
    tmds_serializer ser_green (
        .clk_pixel(clk_pixel), .clk_bit(clk_bit), .reset(reset),
        .data(tmds_green), .out_p(hdmi_out_data_p[1]), .out_n(hdmi_out_data_n[1]));
    tmds_serializer ser_red (
        .clk_pixel(clk_pixel), .clk_bit(clk_bit), .reset(reset),
        .data(tmds_red),   .out_p(hdmi_out_data_p[2]), .out_n(hdmi_out_data_n[2]));
    // The clock pair: 5 bits low, 5 high = one cycle per pixel.
    tmds_serializer ser_clock (
        .clk_pixel(clk_pixel), .clk_bit(clk_bit), .reset(reset),
        .data(10'b0000011111), .out_p(hdmi_out_clk_p), .out_n(hdmi_out_clk_n));
endmodule
