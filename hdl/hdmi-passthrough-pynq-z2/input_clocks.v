`default_nettype none

// =============================================================================
// input_clocks: lock onto the Pi's pixel clock, and keep trying until it works
// =============================================================================
//
// HDMI sends the pixel clock on its own pair, so we don't have to guess the
// rate: a PLL (see hdmi_clocks.v in the colour bars) follows it and makes
//
//     clk_pixel = the Pi's clock            25.175 MHz for 640x480
//     clk_bit   = 5 x the Pi's clock       125.9   MHz, two bits per tick
//
// The PLL's oscillator has to run at 800-1600 MHz, and it runs at 40 x the
// input, so this design accepts pixel clocks from 20 to 40 MHz. The EDID asks
// the Pi for 640x480, which is inside that. Other resolutions need another
// multiplier (and faster logic).
//
// What we don't know is the phase: at which moment within a bit the clock
// edge falls. tmds_receiver.v works that out.
//
// A second PLL makes 200 MHz from the board's own oscillator for IDELAYCTRL,
// the block that calibrates the adjustable input delays: with a 200 MHz
// reference each delay step is 78 picoseconds.
//
// The watchdog
//   A PLL whose input disappears or changes frequency (the Pi reboots, the
//   cable is moved) doesn't reliably recover by itself: it needs a reset. The
//   watchdog runs on the board's oscillator, which never stops, and resets
//   the PLL
//     - every 8 ms while it isn't locked or its output isn't ticking
//     - every second while it is locked but no picture can be found
// =============================================================================
module input_clocks (
    input  wire clk_125,        // board oscillator
    input  wire tmds_clk_p,     // the HDMI IN clock pair
    input  wire tmds_clk_n,
    input  wire aligned,        // from the receivers: we see valid symbols
    output wire clk_pixel,
    output wire clk_bit,
    output wire locked,
    output reg  delay_ready = 0
);
    // ---- the PLL that follows the Pi -----------------------------------------
    wire tmds_clk;
    IBUFDS clk_pin (.I(tmds_clk_p), .IB(tmds_clk_n), .O(tmds_clk));

    reg  pll_reset = 1;
    wire feedback, pixel_unbuffered, bit_unbuffered;
    PLLE2_ADV #(
        .CLKIN1_PERIOD (40.0),   // nominal, in ns
        .DIVCLK_DIVIDE (1),
        .CLKFBOUT_MULT (40),     // oscillator = 25.175 * 40 = 1007 MHz
        .CLKOUT0_DIVIDE(40),     // = the pixel clock
        .CLKOUT0_PHASE (0.0),
        .CLKOUT1_DIVIDE(8),      // = 5 x the pixel clock
        .CLKOUT1_PHASE (0.0),
        .STARTUP_WAIT  ("FALSE")
    ) pll (
        .CLKIN1  (tmds_clk),
        .CLKFBIN (feedback),
        .CLKFBOUT(feedback),
        .CLKOUT0 (pixel_unbuffered),
        .CLKOUT1 (bit_unbuffered),
        .RST     (pll_reset),
        .PWRDWN  (1'b0),
        .LOCKED  (locked)
    );
    BUFG buf_pixel (.I(pixel_unbuffered), .O(clk_pixel));
    BUFG buf_bit   (.I(bit_unbuffered),   .O(clk_bit));

    // ---- 200 MHz reference for the input delays ---------------------------------
    wire ref_feedback, ref_unbuffered, clk_200, ref_locked, idelayctrl_ready;
    PLLE2_ADV #(
        .CLKIN1_PERIOD (8.0),
        .DIVCLK_DIVIDE (1),
        .CLKFBOUT_MULT (8),      // 125 * 8 = 1000 MHz
        .CLKOUT0_DIVIDE(5),      // 1000 / 5 = 200 MHz
        .CLKOUT0_PHASE (0.0),
        .STARTUP_WAIT  ("FALSE")
    ) ref_pll (
        .CLKIN1(clk_125), .CLKFBIN(ref_feedback), .CLKFBOUT(ref_feedback),
        .CLKOUT0(ref_unbuffered), .RST(1'b0), .PWRDWN(1'b0), .LOCKED(ref_locked)
    );
    BUFG buf_ref (.I(ref_unbuffered), .O(clk_200));

    // IDELAYCTRL wants a reset pulse after its clock is stable: count 63
    // ticks after the PLL locks, then release it.
    reg [1:0] ref_locked_sync = 0;
    reg [5:0] ref_count = 0;
    reg       ref_reset = 1;
    always @(posedge clk_200) begin
        ref_locked_sync <= {ref_locked_sync[0], ref_locked};
        if (!ref_locked_sync[1])   begin ref_count <= 0; ref_reset <= 1; end
        else if (ref_count != 6'd63) ref_count <= ref_count + 1'b1;
        else                         ref_reset <= 0;
    end
    IDELAYCTRL delay_calibration (.REFCLK(clk_200), .RST(ref_reset), .RDY(idelayctrl_ready));

    // ---- watchdog ------------------------------------------------------------------
    // Signals from other clock domains go through two or three flip-flops
    // before we look at them.
    reg [3:0] ticks = 0;                       // clk_pixel's sign of life:
    always @(posedge clk_pixel) ticks <= ticks + 1'b1;   // bit 3 flips every 8 pixels

    reg [2:0]  tick_sync = 0;
    reg [1:0]  locked_sync = 0, aligned_sync = 0, ready_sync = 0;
    reg [7:0]  silence = 0;                    // clk_125 ticks since bit 3 last flipped
    reg [26:0] waiting = 0;                    // how long things have been wrong

    wire ticking = (silence != 8'hFF);
    wire clock_ok = locked_sync[1] && ticking;
    // 2^20 / 125 MHz = 8 ms without a clock, 2^27 / 125 MHz = 1.07 s without a picture
    wire give_up = clock_ok ? &waiting : &waiting[19:0];

    always @(posedge clk_125) begin
        tick_sync    <= {tick_sync[1:0], ticks[3]};
        locked_sync  <= {locked_sync[0], locked};
        aligned_sync <= {aligned_sync[0], aligned};
        ready_sync   <= {ready_sync[0], idelayctrl_ready};
        delay_ready  <= ready_sync[1];

        if (tick_sync[2] != tick_sync[1]) silence <= 0;
        else if (ticking)                 silence <= silence + 1'b1;

        if ((clock_ok && aligned_sync[1]) || give_up) waiting <= 0;
        else                                          waiting <= waiting + 1'b1;

        // The reset pulse: on when we give up (and at power-up), off again
        // 64 ticks (half a microsecond) later.
        if (give_up)          pll_reset <= 1;
        else if (waiting[6])  pll_reset <= 0;
    end
endmodule
