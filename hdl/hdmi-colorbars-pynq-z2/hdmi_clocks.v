`default_nettype none

// =============================================================================
// hdmi_clocks: make the pixel clock and the bit clock from the board's 125 MHz
// =============================================================================
//
// Why a PLL?
//   Logic in an FPGA can only divide a clock by counting, and the result is a
//   slow, jittery signal on general routing. Fast, clean clocks come from a
//   PLL (phase-locked loop), a dedicated analog block. It works like this:
//
//     CLKIN --> [ / DIVCLK_DIVIDE ] --> phase detector --> VCO ---+--> / CLKOUT0_DIVIDE --> out0
//                                            ^                    +--> / CLKOUT1_DIVIDE --> out1
//                                            |                    |
//                                            +-- / CLKFBOUT_MULT -+  (feedback)
//
//   The VCO (voltage-controlled oscillator) speeds up or slows down until
//   VCO / MULT equals CLKIN / DIVCLK. So VCO = CLKIN * MULT / DIVCLK, and each
//   output is VCO / its own divider. When the loop has settled, LOCKED goes 1.
//
//   On this chip (Zynq-7020, speed grade -1) the VCO must stay between 800 and
//   1600 MHz.
//
// Our numbers
//   VCO       = 125 MHz * 8 / 1   = 1000 MHz   (in range)
//   clk_pixel = 1000 MHz / 40     =   25 MHz   (one pixel per tick)
//   clk_bit   = 1000 MHz / 8      =  125 MHz   (5 x pixel clock)
//
//   The official 640x480 @ 60 Hz pixel clock is 25.175 MHz. 25.000 MHz gives
//   59.5 frames a second, which every monitor we know of accepts; getting
//   25.175 exactly would need the bigger MMCM block and fractional dividing.
//
//   Both outputs come from the same VCO, so their edges line up: every 5th
//   clk_bit rising edge coincides with a clk_pixel rising edge. The
//   serializers depend on that.
//
// BUFG
//   A PLL output can't drive thousands of flip-flops by itself. BUFG is a
//   global clock buffer: it puts the clock on a dedicated low-skew network
//   that reaches every flip-flop at (almost) the same moment.
// =============================================================================
module hdmi_clocks (
    input  wire clk_125,     // board oscillator
    output wire clk_pixel,   // 25 MHz
    output wire clk_bit,     // 125 MHz
    output wire locked
);
    wire feedback;           // PLL feedback loop: CLKFBOUT straight back to CLKFBIN
    wire pixel_unbuffered, bit_unbuffered;

    // PLLE2_ADV is the Xilinx 7-series PLL "primitive": a hard block the
    // synthesis tool instantiates as-is instead of building it from logic.
    PLLE2_ADV #(
        .CLKIN1_PERIOD (8.0),    // input period in ns (125 MHz), used to check ranges
        .DIVCLK_DIVIDE (1),
        .CLKFBOUT_MULT (8),      // VCO = 125 * 8 = 1000 MHz
        .CLKOUT0_DIVIDE(40),     // 1000 / 40 = 25 MHz
        .CLKOUT0_PHASE (0.0),
        .CLKOUT1_DIVIDE(8),      // 1000 / 8 = 125 MHz
        .CLKOUT1_PHASE (0.0),
        .STARTUP_WAIT  ("FALSE")
    ) pll (
        .CLKIN1  (clk_125),
        .CLKFBIN (feedback),
        .CLKFBOUT(feedback),
        .CLKOUT0 (pixel_unbuffered),
        .CLKOUT1 (bit_unbuffered),
        .RST     (1'b0),         // never reset; it locks on its own at power-up
        .PWRDWN  (1'b0),
        .LOCKED  (locked)
    );

    BUFG buf_pixel (.I(pixel_unbuffered), .O(clk_pixel));
    BUFG buf_bit   (.I(bit_unbuffered),   .O(clk_bit));
endmodule
