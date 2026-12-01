`default_nettype none   // catch typos: undeclared wires are an error

// =============================================================================
// hdmi_colorbars: a 640x480 @ 60 Hz test pattern out of the PYNQ-Z2's HDMI OUT
// =============================================================================
//
// This is the top module: it only wires the four building blocks together.
// Read the files in this order, it is the order the picture flows through:
//
//   1. hdmi_clocks.v       125 MHz board clock -> 25 MHz pixel clock and
//                          125 MHz "bit" clock (a PLL multiplies/divides)
//   2. video_timing.v      counts pixels and lines, makes hsync/vsync and
//                          "this pixel is visible" (de)
//   3. (this file)         decides the colour of each visible pixel
//   4. tmds_encoder.v      turns each 8-bit colour into a 10-bit TMDS symbol
//   5. tmds_serializer.v   shifts the 10 bits out of a pin at 250 Mbit/s
//
//   125 MHz --> PLL --+-- 25 MHz pixel clk --> timing --> pattern --> 3x encoder --+
//                     |                                                            |
//                     +-- 125 MHz bit clk ----------------------------> 4x serializer --> HDMI pins
//
// What goes down the HDMI cable
// -----------------------------
// Four differential pairs (each is two wires carrying opposite voltages, so
// noise that hits both wires cancels out):
//   data 0 = blue  (also carries hsync and vsync during blanking)
//   data 1 = green
//   data 2 = red
//   clock  = one cycle per pixel (25 MHz here), so the monitor knows the rate
// Each data pair sends 10 bits per pixel, so it runs at 10 x 25 MHz = 250
// Mbit/s. Sending only video, with no audio or "data islands", is DVI mode.
// Every HDMI monitor and TV accepts it; we'll add HDMI extras later if needed.
//
// LEDs, to help when the screen stays black
//   LD0  blinks about once a second: the PLL's pixel clock is running
//   LD1  on: the PLL has locked (its clocks are stable)
//   LD2  the HDMI hot-plug-detect pin as read (a monitor drives this; see the
//        note in the .xdc)
//   LD3  on: reset is released and pixels are flowing
// =============================================================================
module hdmi_colorbars (
    input  wire       clk,            // 125 MHz oscillator, pin H16

    output wire       hdmi_out_clk_p, // TMDS clock pair
    output wire       hdmi_out_clk_n,
    output wire [2:0] hdmi_out_data_p, // TMDS data pairs: [0]=blue [1]=green [2]=red
    output wire [2:0] hdmi_out_data_n,
    input  wire       hdmi_out_hpd,   // hot plug detect from the monitor

    output wire [3:0] led
);
    // -------------------------------------------------------------------------
    // 1. Clocks
    // -------------------------------------------------------------------------
    wire clk_pixel;   // 25 MHz: one tick per pixel
    wire clk_bit;     // 125 MHz: 5x the pixel clock; the serializer sends 2 bits
                      // per tick (rising + falling edge), so 10 bits per pixel
    wire locked;      // the PLL's "my outputs are stable" flag

    hdmi_clocks clocks (
        .clk_125  (clk),
        .clk_pixel(clk_pixel),
        .clk_bit  (clk_bit),
        .locked   (locked)
    );

    // Reset for everything in the pixel clock domain. While the PLL is not
    // locked, its clocks may be the wrong frequency, so we hold the logic in
    // reset. `locked` is not synchronous to clk_pixel, so pass it through a
    // short shift register (a "reset synchronizer"): reset turns on at once,
    // but turns off only on a clean clk_pixel edge, a few cycles later. The
    // serializers need that clean release (see tmds_serializer.v).
    reg [3:0] reset_shift = 4'hF;
    always @(posedge clk_pixel or negedge locked)
        if (!locked) reset_shift <= 4'hF;
        else         reset_shift <= {reset_shift[2:0], 1'b0};
    wire reset = reset_shift[3];

    // -------------------------------------------------------------------------
    // 2. Video timing: where on the screen are we?
    // -------------------------------------------------------------------------
    wire [9:0] x, y;      // pixel column 0..799 and line 0..524
    wire       de;        // 1 = visible pixel (x < 640 and y < 480)
    wire       hsync, vsync;

    video_timing timing (
        .clk  (clk_pixel),
        .reset(reset),
        .x    (x),
        .y    (y),
        .de   (de),
        .hsync(hsync),
        .vsync(vsync)
    );

    // -------------------------------------------------------------------------
    // 3. The picture
    // -------------------------------------------------------------------------
    // Top two thirds: the classic 8 colour bars, 80 pixels wide each.
    // Bottom third: a grey ramp, black on the left to white on the right.
    // Around the edge: a 1-pixel white frame, so you can see whether the
    // monitor shows the whole picture or crops ("overscans") the edges.
    //
    // The bars are in the standard SMPTE order, from bright to dark: white,
    // yellow, cyan, green, magenta, red, blue, black. Each colour is 24 bits
    // written as hex RRGGBB, like in HTML.
    reg  [7:0] red, green, blue;
    reg        de_q, hsync_q, vsync_q;   // timing delayed to line up with the colour

    wire [2:0] bar = (x < 80)  ? 3'd0 : (x < 160) ? 3'd1 : (x < 240) ? 3'd2 :
                     (x < 320) ? 3'd3 : (x < 400) ? 3'd4 : (x < 480) ? 3'd5 :
                     (x < 560) ? 3'd6 : 3'd7;
    wire [23:0] bar_rgb =
        (bar == 3'd0) ? 24'hFFFFFF : (bar == 3'd1) ? 24'hFFFF00 :
        (bar == 3'd2) ? 24'h00FFFF : (bar == 3'd3) ? 24'h00FF00 :
        (bar == 3'd4) ? 24'hFF00FF : (bar == 3'd5) ? 24'hFF0000 :
        (bar == 3'd6) ? 24'h0000FF :                 24'h000000;

    // Grey ramp: 640 pixels -> 256 levels, so level = x * 256 / 640 = x * 2 / 5.
    // x*2/5 needs a divider; x*410/1024 is the same within 0.1% and is just a
    // multiply and a shift (dropping the low 10 bits).
    wire [18:0] ramp_product = x * 10'd410;
    wire [7:0]  grey = ramp_product[17:10];

    wire border = (x == 0) || (x == 639) || (y == 0) || (y == 479);

    // One clock of pipeline: register the colour and delay de/hsync/vsync by
    // the same one clock so they still describe the same pixel.
    always @(posedge clk_pixel) begin
        if (border)            {red, green, blue} <= 24'hFFFFFF;
        else if (y < 320)      {red, green, blue} <= bar_rgb;
        else                   {red, green, blue} <= {grey, grey, grey};
        de_q    <= de;
        hsync_q <= hsync;
        vsync_q <= vsync;
    end

    // -------------------------------------------------------------------------
    // 4. TMDS encoding: 8 colour bits -> 10 line bits, one encoder per colour
    // -------------------------------------------------------------------------
    // During blanking (de=0) the encoders send one of four special control
    // symbols instead of colour. Only the blue channel's two control bits mean
    // anything: they carry hsync and vsync. That is how the monitor learns
    // where lines and frames start.
    wire [9:0] tmds_red, tmds_green, tmds_blue;

    tmds_encoder enc_blue (
        .clk(clk_pixel), .reset(reset),
        .data(blue),  .de(de_q), .ctrl({vsync_q, hsync_q}), .tmds(tmds_blue));
    tmds_encoder enc_green (
        .clk(clk_pixel), .reset(reset),
        .data(green), .de(de_q), .ctrl(2'b00),              .tmds(tmds_green));
    tmds_encoder enc_red (
        .clk(clk_pixel), .reset(reset),
        .data(red),   .de(de_q), .ctrl(2'b00),              .tmds(tmds_red));

    // -------------------------------------------------------------------------
    // 5. Serialize: 10 bits per pixel clock -> one bit at a time on the pins
    // -------------------------------------------------------------------------
    tmds_serializer ser_blue (
        .clk_pixel(clk_pixel), .clk_bit(clk_bit), .reset(reset),
        .data(tmds_blue),  .out_p(hdmi_out_data_p[0]), .out_n(hdmi_out_data_n[0]));
    tmds_serializer ser_green (
        .clk_pixel(clk_pixel), .clk_bit(clk_bit), .reset(reset),
        .data(tmds_green), .out_p(hdmi_out_data_p[1]), .out_n(hdmi_out_data_n[1]));
    tmds_serializer ser_red (
        .clk_pixel(clk_pixel), .clk_bit(clk_bit), .reset(reset),
        .data(tmds_red),   .out_p(hdmi_out_data_p[2]), .out_n(hdmi_out_data_n[2]));

    // The clock pair is serialized too, as the pattern 0000011111: five bits
    // low then five high = exactly one 25 MHz cycle per pixel. Sending it
    // through an identical serializer keeps it lined up with the data pairs.
    tmds_serializer ser_clock (
        .clk_pixel(clk_pixel), .clk_bit(clk_bit), .reset(reset),
        .data(10'b0000011111), .out_p(hdmi_out_clk_p), .out_n(hdmi_out_clk_n));

    // -------------------------------------------------------------------------
    // Status LEDs
    // -------------------------------------------------------------------------
    reg [24:0] heartbeat = 0;   // 2^24 ticks of 25 MHz = 0.67 s per LED toggle
    always @(posedge clk_pixel)
        heartbeat <= heartbeat + 1;

    assign led = {~reset, hdmi_out_hpd, locked, heartbeat[24]};
endmodule
