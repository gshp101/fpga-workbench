`default_nettype none   // catch typos: undeclared wires are an error

// =============================================================================
// hdmi_passthrough: HDMI IN -> pixels -> HDMI OUT on the PYNQ-Z2
// =============================================================================
//
// A Raspberry Pi goes into HDMI IN, a monitor into HDMI OUT. Every pixel is
// fully decoded to 8-bit red, green and blue in between, so there is one
// place (section 5 below) where a design can change the picture. For now that
// place does one thing: hold BTN0 and the colours invert, which proves the
// picture really goes through our logic.
//
// Read the files in this order, it is the order things happen:
//
//   1. edid_rom.v         tells the Pi which picture format to send
//   2. input_clocks.v     locks onto the Pi's pixel clock
//   3. tmds_receiver.v    one per colour: serial bits -> aligned 10-bit symbols
//   4. tmds_decoder.v     10-bit symbols -> 8-bit colour, or a sync symbol
//   5. channel_align.v    lines the three colours up with each other
//   6. (this file)        the picture as plain RGB
//   7. tmds_encoder.v, tmds_serializer.v   the same output path as the colour
//                         bars; the files are shared from ../hdmi-colorbars-pynq-z2
//
//                      +--> PLL --> clk_pixel, clk_bit (everything below runs on these)
//   HDMI IN  clock  ---+
//            blue   ------> receiver --> decoder --+
//            green  ------> receiver --> decoder --+--> align --> RGB --> encoders,
//            red    ------> receiver --> decoder --+                      serializers --> HDMI OUT
//            DDC    <-----> edid_rom
//
// There is no frame buffer: the output uses the Pi's own clock and pixels
// leave well under a microsecond after they arrive.
//
// Copy-protected (HDCP) sources will not work and are not meant to: the
// design doesn't answer HDCP requests, so such a source shows nothing. A
// Raspberry Pi desktop isn't protected.
//
// LEDs, in the order things come alive
//   LD0  on: the Pi has read our EDID (it knows a "monitor" is there)
//   LD1  on: locked to the Pi's pixel clock
//   LD2  on: all three colour channels are aligned
//   LD3  blinks about once a second while frames are passing through
// =============================================================================
module hdmi_passthrough (
    input  wire       clk,             // 125 MHz oscillator, pin H16

    input  wire       hdmi_in_clk_p,   // from the Raspberry Pi
    input  wire       hdmi_in_clk_n,
    input  wire [2:0] hdmi_in_data_p,  // [0]=blue [1]=green [2]=red
    input  wire [2:0] hdmi_in_data_n,
    output wire       hdmi_in_hpd,     // hot plug: 1 = "a monitor is connected"
    input  wire       hdmi_in_scl,     // DDC: the I2C bus the Pi reads our EDID on
    inout  wire       hdmi_in_sda,

    output wire       hdmi_out_clk_p,  // to the monitor
    output wire       hdmi_out_clk_n,
    output wire [2:0] hdmi_out_data_p,
    output wire [2:0] hdmi_out_data_n,

    input  wire       btn0,            // hold to invert the colours
    output wire [3:0] led
);
    // -------------------------------------------------------------------------
    // 1. Introduce ourselves to the Pi
    // -------------------------------------------------------------------------
    // Keep hot plug low for half a second after loading, then raise it. If the
    // Pi was already on, it sees a monitor being unplugged and plugged in, and
    // reads our EDID afresh.
    reg [26:0] hpd_timer = 0;
    always @(posedge clk)
        if (!hpd_timer[26]) hpd_timer <= hpd_timer + 1'b1;   // 2^26 / 125 MHz = 0.54 s
    assign hdmi_in_hpd = hpd_timer[26];

    wire edid_was_read;
    edid_rom edid (
        .clk(clk), .scl(hdmi_in_scl), .sda(hdmi_in_sda), .was_read(edid_was_read));

    // -------------------------------------------------------------------------
    // 2. Clocks, recovered from the Pi's clock pair
    // -------------------------------------------------------------------------
    wire clk_pixel;    // the Pi's pixel clock, 25.175 MHz
    wire clk_bit;      // 5x that: two bits per tick (rising and falling edge)
    wire delay_ready;  // the input delay lines are calibrated
    wire locked;       // clk_pixel and clk_bit are good
    wire aligned;      // all three receivers have found their symbols

    input_clocks clocks (
        .clk_125  (clk),
        .tmds_clk_p(hdmi_in_clk_p), .tmds_clk_n(hdmi_in_clk_n),
        .aligned  (aligned),
        .clk_pixel(clk_pixel), .clk_bit(clk_bit),
        .locked   (locked), .delay_ready(delay_ready)
    );

    // Reset for the pixel clock domain: on at once, off on a clean clock edge
    // (see hdmi_colorbars.v for why).
    wire      clocks_good = locked && delay_ready;
    reg [3:0] reset_shift = 4'hF;
    always @(posedge clk_pixel or negedge clocks_good)
        if (!clocks_good) reset_shift <= 4'hF;
        else              reset_shift <= {reset_shift[2:0], 1'b0};
    wire reset = reset_shift[3];

    // -------------------------------------------------------------------------
    // 3 and 4. Receive and decode the three colours
    // -------------------------------------------------------------------------
    wire [2:0]  ch_aligned;
    wire [2:0]  ch_de;
    wire [23:0] ch_data;     // {red, green, blue}, 8 bits each
    wire [5:0]  ch_ctrl;     // 2 control bits per channel

    genvar i;
    generate
        for (i = 0; i < 3; i = i + 1) begin : channel
            wire [9:0] symbol;
            tmds_receiver receiver (
                .clk_pixel(clk_pixel), .clk_bit(clk_bit), .reset(reset),
                .in_p(hdmi_in_data_p[i]), .in_n(hdmi_in_data_n[i]),
                .symbol(symbol), .aligned(ch_aligned[i]));
            tmds_decoder decoder (
                .clk(clk_pixel), .tmds(symbol),
                .data(ch_data[8*i +: 8]), .de(ch_de[i]), .ctrl(ch_ctrl[2*i +: 2]));
        end
    endgenerate
    assign aligned = &ch_aligned;

    // -------------------------------------------------------------------------
    // 5. The picture, as plain RGB
    // -------------------------------------------------------------------------
    wire [7:0] red, green, blue;
    wire       de, hsync, vsync;     // de = 1: this is a visible pixel

    channel_align align (
        .clk(clk_pixel), .reset(!aligned),
        .in_data(ch_data), .in_de(ch_de), .in_ctrl(ch_ctrl[1:0]),
        .red(red), .green(green), .blue(blue), .de(de), .hsync(hsync), .vsync(vsync));

    // The button isn't synchronous to clk_pixel: two flip-flops make it safe.
    reg [1:0] btn_sync = 0;
    always @(posedge clk_pixel) btn_sync <= {btn_sync[0], btn0};

    // >>> This is where the picture can be changed. <<<
    // One register stage: whatever happens to the colours, delay de, hsync and
    // vsync by the same number of clocks so they still describe the same pixel.
    reg [7:0] out_red, out_green, out_blue;
    reg       out_de, out_hsync, out_vsync;
    always @(posedge clk_pixel) begin
        out_red   <= btn_sync[1] ? ~red   : red;
        out_green <= btn_sync[1] ? ~green : green;
        out_blue  <= btn_sync[1] ? ~blue  : blue;
        out_de    <= de;
        out_hsync <= hsync;
        out_vsync <= vsync;
    end

    // -------------------------------------------------------------------------
    // 6. Send it out again, exactly like the colour bars do
    // -------------------------------------------------------------------------
    wire [9:0] tmds_red, tmds_green, tmds_blue;

    // Until the input is aligned the encoders stay in reset and send blanking,
    // so the monitor shows "no signal" and not random noise.
    reg encoder_reset = 1;
    always @(posedge clk_pixel) encoder_reset <= reset || !aligned;

    tmds_encoder enc_blue (
        .clk(clk_pixel), .reset(encoder_reset),
        .data(out_blue),  .de(out_de), .ctrl({out_vsync, out_hsync}), .tmds(tmds_blue));
    tmds_encoder enc_green (
        .clk(clk_pixel), .reset(encoder_reset),
        .data(out_green), .de(out_de), .ctrl(2'b00), .tmds(tmds_green));
    tmds_encoder enc_red (
        .clk(clk_pixel), .reset(encoder_reset),
        .data(out_red),   .de(out_de), .ctrl(2'b00), .tmds(tmds_red));

    tmds_serializer ser_blue (
        .clk_pixel(clk_pixel), .clk_bit(clk_bit), .reset(reset),
        .data(tmds_blue),  .out_p(hdmi_out_data_p[0]), .out_n(hdmi_out_data_n[0]));
    tmds_serializer ser_green (
        .clk_pixel(clk_pixel), .clk_bit(clk_bit), .reset(reset),
        .data(tmds_green), .out_p(hdmi_out_data_p[1]), .out_n(hdmi_out_data_n[1]));
    tmds_serializer ser_red (
        .clk_pixel(clk_pixel), .clk_bit(clk_bit), .reset(reset),
        .data(tmds_red),   .out_p(hdmi_out_data_p[2]), .out_n(hdmi_out_data_n[2]));
    tmds_serializer ser_clock (
        .clk_pixel(clk_pixel), .clk_bit(clk_bit), .reset(reset),
        .data(10'b0000011111), .out_p(hdmi_out_clk_p), .out_n(hdmi_out_clk_n));

    // -------------------------------------------------------------------------
    // Status LEDs
    // -------------------------------------------------------------------------
    // Count frames (vsync edges): bit 5 of the count toggles every 32 frames,
    // about half a second at 60 frames a second.
    reg       vsync_before = 0;
    reg [5:0] frames = 0;
    always @(posedge clk_pixel) begin
        vsync_before <= vsync;
        if (vsync && !vsync_before) frames <= frames + 1'b1;
    end

    assign led = {frames[5] && aligned, aligned, locked, edid_was_read};
endmodule
