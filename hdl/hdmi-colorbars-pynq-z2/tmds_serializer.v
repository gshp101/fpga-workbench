`default_nettype none

// =============================================================================
// tmds_serializer: send a 10-bit symbol per pixel clock out of one HDMI pair
// =============================================================================
//
// The problem: 10 bits per 25 MHz pixel = 250 Mbit/s on each wire pair. A
// normal flip-flop in the fabric can't toggle a pin that fast reliably.
//
// The answer is OSERDESE2, an "output serializer" built into every I/O pin
// of 7-series chips. You hand it a parallel word on a slow clock (CLKDIV)
// and it shifts the bits out on a fast clock (CLK). In DDR mode it sends a
// bit on both the rising and the falling edge of CLK:
//
//     clk_bit = 125 MHz, 2 bits per cycle  -> 250 Mbit/s
//     clk_pixel = 25 MHz = clk_bit / 5     -> 10 bits per pixel
//
// One OSERDESE2 can serialize at most 8 bits. For 10 bits, two of them are
// chained: the MASTER (on the real pin) takes bits 0-7, the SLAVE (on the
// unused neighbouring I/O) takes bits 8-9 and feeds them to the master
// through the SHIFTOUT -> SHIFTIN wires. In "width expansion" the slave's
// D1 and D2 are unused and bits 8 and 9 go on its D3 and D4 (Xilinx UG471,
// "OSERDESE2 Width Expansion").
//
// D1 is sent first, so bit 0 of the TMDS symbol leaves first, as DVI wants.
//
// Reset: the serializer must come out of reset synchronously to CLKDIV after
// both clocks are running, or the master and slave may start out of step.
// The top module's reset synchronizer takes care of that.
//
// OBUFDS: the pin driver. It takes one signal and drives a differential pair:
// O = the signal, OB = its inverse. The I/O standard (TMDS_33, set in the
// .xdc) makes it a current-mode driver suitable for HDMI.
// =============================================================================
module tmds_serializer (
    input  wire       clk_pixel,   // 25 MHz, CLKDIV: loads a new 10-bit word
    input  wire       clk_bit,     // 125 MHz, CLK: shifts bits out (both edges)
    input  wire       reset,       // synchronous to clk_pixel
    input  wire [9:0] data,        // TMDS symbol, bit 0 goes out first
    output wire       out_p,       // HDMI pair, + wire
    output wire       out_n        // HDMI pair, - wire
);
    wire serial;              // the 250 Mbit/s bit stream
    wire shift1, shift2;      // slave -> master cascade

    OSERDESE2 #(
        .DATA_RATE_OQ  ("DDR"),
        .DATA_RATE_TQ  ("SDR"),
        .DATA_WIDTH    (10),
        .SERDES_MODE   ("MASTER"),
        .TRISTATE_WIDTH(1)
    ) master (
        .CLK      (clk_bit),
        .CLKDIV   (clk_pixel),
        .D1(data[0]), .D2(data[1]), .D3(data[2]), .D4(data[3]),
        .D5(data[4]), .D6(data[5]), .D7(data[6]), .D8(data[7]),
        .SHIFTIN1 (shift1),
        .SHIFTIN2 (shift2),
        .OCE      (1'b1),     // output clock enable: always on
        .TCE      (1'b0),     // we never tri-state the pin
        .T1(1'b0), .T2(1'b0), .T3(1'b0), .T4(1'b0),
        .RST      (reset),
        .OQ       (serial),
        .SHIFTOUT1(),
        .SHIFTOUT2(),
        .OFB(), .TQ(), .TFB(), .TBYTEOUT(),
        .TBYTEIN  (1'b0)
    );

    OSERDESE2 #(
        .DATA_RATE_OQ  ("DDR"),
        .DATA_RATE_TQ  ("SDR"),
        .DATA_WIDTH    (10),
        .SERDES_MODE   ("SLAVE"),
        .TRISTATE_WIDTH(1)
    ) slave (
        .CLK      (clk_bit),
        .CLKDIV   (clk_pixel),
        .D1(1'b0), .D2(1'b0), .D3(data[8]), .D4(data[9]),
        .D5(1'b0), .D6(1'b0), .D7(1'b0), .D8(1'b0),
        .SHIFTIN1 (1'b0),
        .SHIFTIN2 (1'b0),
        .OCE      (1'b1),
        .TCE      (1'b0),
        .T1(1'b0), .T2(1'b0), .T3(1'b0), .T4(1'b0),
        .RST      (reset),
        .OQ       (),
        .SHIFTOUT1(shift1),
        .SHIFTOUT2(shift2),
        .OFB(), .TQ(), .TFB(), .TBYTEOUT(),
        .TBYTEIN  (1'b0)
    );

    OBUFDS pin_driver (.I(serial), .O(out_p), .OB(out_n));
endmodule
