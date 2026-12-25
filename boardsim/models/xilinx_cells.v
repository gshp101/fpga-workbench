// =============================================================================
// Simulation models of the Xilinx 7-series "primitives" our designs use
// =============================================================================
//
// A primitive is a hard block inside the chip (a PLL, an I/O serializer, a
// clock buffer). Synthesis (yosys) doesn't build these out of logic, it just
// places them, so a simulator has no idea what they do unless someone writes
// a model. Xilinx ships models with Vivado (the "unisims"), but they are big,
// licensed, and lean on simulator features Verilator doesn't have. These are
// small, readable stand-ins that behave the same at the level our designs
// care about.
//
// Rules for these models:
//   * Every port and parameter a real design might connect must exist, or
//     the build stops with "pin not found". Ports we don't model are accepted
//     and ignored (outputs read 0).
//   * Timing is in picoseconds (`timescale 1ps/1ps below), so a 125 MHz clock
//     is "#4000" per half period.
//   * What isn't modelled is listed in each module's comment. If your design
//     needs more, extend the model here; the whole simulator uses this file.
//
// Simplifications that matter:
//   * PLL/MMCM: outputs start after a short pretend lock time (64 input
//     clocks, real chips take ~10-100 us), all in phase, 50% duty cycle.
//     Outputs with a divider of 1 (the default) are treated as unused and stay
//     low, because a VCO-speed clock would make the simulation crawl and no
//     fabric logic can run that fast anyway. CLKFBOUT stays low: real PLLs
//     need the feedback loop, the model doesn't.
//   * OSERDESE2: DDR and SDR, widths 2..8 on one block and 10 with a MASTER +
//     SLAVE pair (what HDMI uses). Tristate (T*, TQ) is not modelled.
// =============================================================================
`timescale 1ps/1ps
/* verilator lint_off UNUSEDSIGNAL */
/* verilator lint_off UNUSEDPARAM */
/* verilator lint_off UNDRIVEN */
/* verilator lint_off WIDTHTRUNC */
/* verilator lint_off WIDTHEXPAND */
/* verilator lint_off REALCVT */
/* verilator lint_off DECLFILENAME */
/* verilator lint_off MULTIDRIVEN */
/* verilator lint_off ZERODLY */

// ---- clock buffers and pin buffers: in = out ---------------------------------

module BUFG  (input wire I, output wire O); assign O = I; endmodule
module BUFH  (input wire I, output wire O); assign O = I; endmodule
module BUFIO (input wire I, output wire O); assign O = I; endmodule
module IBUFG (input wire I, output wire O); assign O = I; endmodule
module BUFGCE (input wire I, input wire CE, output wire O);
    // Real BUFGCE stops the clock glitch-free while CE is low.
    reg en = 1'b0;
    always @(negedge I) en <= CE;
    assign O = I & en;
endmodule
module BUFGMUX (input wire I0, input wire I1, input wire S, output wire O);
    assign O = S ? I1 : I0;
endmodule
module IBUF #(parameter IBUF_LOW_PWR = "TRUE", parameter IOSTANDARD = "DEFAULT")
    (input wire I, output wire O); assign O = I; endmodule
module OBUF #(parameter IOSTANDARD = "DEFAULT", parameter SLEW = "SLOW", parameter DRIVE = 12)
    (input wire I, output wire O); assign O = I; endmodule

// A two-way pin. T = 1 lets go of the wire, T = 0 drives I onto it.
module IOBUF #(parameter IBUF_LOW_PWR = "TRUE", parameter IOSTANDARD = "DEFAULT",
               parameter SLEW = "SLOW", parameter DRIVE = 12)
    (inout wire IO, output wire O, input wire I, input wire T);
    assign IO = T ? 1'bz : I;
    assign O  = IO;
endmodule

// Differential pins: the pair is just a signal and its inverse.
module OBUFDS #(parameter IOSTANDARD = "DEFAULT", parameter SLEW = "SLOW")
    (input wire I, output wire O, output wire OB);
    assign O  = I;
    assign OB = ~I;
endmodule
module IBUFDS #(parameter DIFF_TERM = "FALSE", parameter IBUF_LOW_PWR = "TRUE",
                parameter IOSTANDARD = "DEFAULT")
    (input wire I, input wire IB, output wire O);
    assign O = I;
endmodule
module IBUFGDS #(parameter DIFF_TERM = "FALSE", parameter IBUF_LOW_PWR = "TRUE",
                 parameter IOSTANDARD = "DEFAULT")
    (input wire I, input wire IB, output wire O);
    assign O = I;
endmodule

// ---- the clock generator shared by the PLL and MMCM models -------------------
//
// One process toggles all seven outputs. Doing it in one place matters: when
// two outputs have an edge at the same instant (the 25 MHz pixel clock and the
// 125 MHz bit clock line up every 5th bit clock), they change in the very same
// step, so logic clocked by both sees a consistent picture, like on the chip.
module boardsim_clkgen #(
    parameter integer HALF0 = 0, parameter integer HALF1 = 0, parameter integer HALF2 = 0,
    parameter integer HALF3 = 0, parameter integer HALF4 = 0, parameter integer HALF5 = 0,
    parameter integer HALF6 = 0,     // half period of each output in ps, 0 = output unused
    parameter integer DELAY0 = 0, parameter integer DELAY1 = 0, parameter integer DELAY2 = 0,
    parameter integer DELAY3 = 0, parameter integer DELAY4 = 0, parameter integer DELAY5 = 0,
    parameter integer DELAY6 = 0     // phase shift of each output, in ps
) (
    input  wire       run,          // 1 = locked, outputs toggle
    output reg  [6:0] clk_out = 7'b0
);
    longint half [0:6];
    longint next [0:6];
    longint now, soonest;
    integer i;

    initial begin
        half[0] = HALF0; half[1] = HALF1; half[2] = HALF2; half[3] = HALF3;
        half[4] = HALF4; half[5] = HALF5; half[6] = HALF6;
    end

    always begin
        clk_out = 7'b0;
        @(posedge run);
        now = $time;
        next[0] = now + DELAY0; next[1] = now + DELAY1; next[2] = now + DELAY2;
        next[3] = now + DELAY3; next[4] = now + DELAY4; next[5] = now + DELAY5;
        next[6] = now + DELAY6;
        while (run) begin
            // Find the next edge of any used output, wait for it, then flip
            // every output that has an edge at exactly that time.
            soonest = 64'h7fffffffffffffff;
            for (i = 0; i < 7; i = i + 1)
                if (half[i] != 0 && next[i] < soonest) soonest = next[i];
            if (soonest == 64'h7fffffffffffffff) begin
                @(negedge run);              // nothing to generate
            end else begin
                if (soonest > $time) #(soonest - $time);
                for (i = 0; i < 7; i = i + 1)
                    if (half[i] != 0 && next[i] == soonest) begin
                        clk_out[i] = ~clk_out[i];
                        next[i] = next[i] + half[i];
                    end
            end
        end
    end
endmodule

// The lock counter: LOCKED rises after LOCK_CYCLES input clocks, drops on RST.
module boardsim_lock #(parameter integer LOCK_CYCLES = 64) (
    input wire clkin, input wire rst, output reg locked = 1'b0
);
    integer count = 0;
    always @(posedge clkin or posedge rst)
        if (rst) begin
            count  <= 0;
            locked <= 1'b0;
        end else if (count < LOCK_CYCLES) begin
            count <= count + 1;
        end else begin
            locked <= 1'b1;
        end
endmodule

// ---- PLLE2_BASE / PLLE2_ADV -------------------------------------------------
//
// VCO = CLKIN * CLKFBOUT_MULT / DIVCLK_DIVIDE, each output = VCO / CLKOUTn_DIVIDE.
// Not modelled: CLKIN2/CLKINSEL (always CLKIN1), the DRP (DCLK/DEN/...),
// duty cycles other than 50%, jitter. CLKIN1_PERIOD must be set (it is in
// every real design, the tools need it too).
module PLLE2_ADV #(
    parameter BANDWIDTH = "OPTIMIZED", parameter COMPENSATION = "ZHOLD",
    parameter STARTUP_WAIT = "FALSE",
    parameter real CLKIN1_PERIOD = 0.0, parameter real CLKIN2_PERIOD = 0.0,
    parameter integer DIVCLK_DIVIDE = 1, parameter integer CLKFBOUT_MULT = 5,
    parameter real CLKFBOUT_PHASE = 0.0,
    parameter integer CLKOUT0_DIVIDE = 1, parameter real CLKOUT0_PHASE = 0.0, parameter real CLKOUT0_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT1_DIVIDE = 1, parameter real CLKOUT1_PHASE = 0.0, parameter real CLKOUT1_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT2_DIVIDE = 1, parameter real CLKOUT2_PHASE = 0.0, parameter real CLKOUT2_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT3_DIVIDE = 1, parameter real CLKOUT3_PHASE = 0.0, parameter real CLKOUT3_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT4_DIVIDE = 1, parameter real CLKOUT4_PHASE = 0.0, parameter real CLKOUT4_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT5_DIVIDE = 1, parameter real CLKOUT5_PHASE = 0.0, parameter real CLKOUT5_DUTY_CYCLE = 0.5,
    parameter real REF_JITTER1 = 0.010, parameter real REF_JITTER2 = 0.010,
    parameter [0:0] IS_CLKINSEL_INVERTED = 1'b0, parameter [0:0] IS_PWRDWN_INVERTED = 1'b0,
    parameter [0:0] IS_RST_INVERTED = 1'b0
) (
    input  wire CLKIN1, input wire CLKIN2, input wire CLKINSEL, input wire CLKFBIN,
    input  wire RST, input wire PWRDWN,
    input  wire DCLK, input wire DEN, input wire DWE, input wire [6:0] DADDR, input wire [15:0] DI,
    output wire CLKOUT0, output wire CLKOUT1, output wire CLKOUT2, output wire CLKOUT3,
    output wire CLKOUT4, output wire CLKOUT5,
    output wire CLKFBOUT, output wire LOCKED,
    output wire [15:0] DO, output wire DRDY
);
    // Periods in ps. VCO period = input period * DIVCLK / MULT.
    localparam real VCO_PS = CLKIN1_PERIOD * 1000.0 * DIVCLK_DIVIDE / CLKFBOUT_MULT;
    function integer half_ps(input integer div);
        half_ps = (div <= 1) ? 0 : $rtoi(VCO_PS * div / 2.0 + 0.5);
    endfunction
    function integer delay_ps(input integer div, input real phase);
        delay_ps = $rtoi(VCO_PS * div * phase / 360.0 + 0.5);
    endfunction

    wire       locked;
    wire [6:0] out;
    boardsim_lock lock (.clkin(CLKIN1), .rst(RST ^ IS_RST_INVERTED), .locked(locked));
    boardsim_clkgen #(
        .HALF0(half_ps(CLKOUT0_DIVIDE)), .HALF1(half_ps(CLKOUT1_DIVIDE)),
        .HALF2(half_ps(CLKOUT2_DIVIDE)), .HALF3(half_ps(CLKOUT3_DIVIDE)),
        .HALF4(half_ps(CLKOUT4_DIVIDE)), .HALF5(half_ps(CLKOUT5_DIVIDE)),
        .DELAY0(delay_ps(CLKOUT0_DIVIDE, CLKOUT0_PHASE)), .DELAY1(delay_ps(CLKOUT1_DIVIDE, CLKOUT1_PHASE)),
        .DELAY2(delay_ps(CLKOUT2_DIVIDE, CLKOUT2_PHASE)), .DELAY3(delay_ps(CLKOUT3_DIVIDE, CLKOUT3_PHASE)),
        .DELAY4(delay_ps(CLKOUT4_DIVIDE, CLKOUT4_PHASE)), .DELAY5(delay_ps(CLKOUT5_DIVIDE, CLKOUT5_PHASE))
    ) gen (.run(locked), .clk_out(out));

    initial if (CLKIN1_PERIOD == 0.0)
        $display("%%Warning: PLLE2 %m: CLKIN1_PERIOD is not set, the simulated PLL can't make clocks");

    assign {CLKOUT5, CLKOUT4, CLKOUT3, CLKOUT2, CLKOUT1, CLKOUT0} = out[5:0];
    assign CLKFBOUT = 1'b0;
    assign LOCKED   = locked;
    assign DO       = 16'h0;
    assign DRDY     = 1'b0;
endmodule

module PLLE2_BASE #(
    parameter BANDWIDTH = "OPTIMIZED", parameter STARTUP_WAIT = "FALSE",
    parameter real CLKIN1_PERIOD = 0.0,
    parameter integer DIVCLK_DIVIDE = 1, parameter integer CLKFBOUT_MULT = 5,
    parameter real CLKFBOUT_PHASE = 0.0,
    parameter integer CLKOUT0_DIVIDE = 1, parameter real CLKOUT0_PHASE = 0.0, parameter real CLKOUT0_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT1_DIVIDE = 1, parameter real CLKOUT1_PHASE = 0.0, parameter real CLKOUT1_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT2_DIVIDE = 1, parameter real CLKOUT2_PHASE = 0.0, parameter real CLKOUT2_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT3_DIVIDE = 1, parameter real CLKOUT3_PHASE = 0.0, parameter real CLKOUT3_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT4_DIVIDE = 1, parameter real CLKOUT4_PHASE = 0.0, parameter real CLKOUT4_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT5_DIVIDE = 1, parameter real CLKOUT5_PHASE = 0.0, parameter real CLKOUT5_DUTY_CYCLE = 0.5,
    parameter real REF_JITTER1 = 0.010
) (
    input  wire CLKIN1, input wire CLKFBIN, input wire RST, input wire PWRDWN,
    output wire CLKOUT0, output wire CLKOUT1, output wire CLKOUT2, output wire CLKOUT3,
    output wire CLKOUT4, output wire CLKOUT5, output wire CLKFBOUT, output wire LOCKED
);
    PLLE2_ADV #(
        .CLKIN1_PERIOD(CLKIN1_PERIOD), .DIVCLK_DIVIDE(DIVCLK_DIVIDE), .CLKFBOUT_MULT(CLKFBOUT_MULT),
        .CLKOUT0_DIVIDE(CLKOUT0_DIVIDE), .CLKOUT0_PHASE(CLKOUT0_PHASE),
        .CLKOUT1_DIVIDE(CLKOUT1_DIVIDE), .CLKOUT1_PHASE(CLKOUT1_PHASE),
        .CLKOUT2_DIVIDE(CLKOUT2_DIVIDE), .CLKOUT2_PHASE(CLKOUT2_PHASE),
        .CLKOUT3_DIVIDE(CLKOUT3_DIVIDE), .CLKOUT3_PHASE(CLKOUT3_PHASE),
        .CLKOUT4_DIVIDE(CLKOUT4_DIVIDE), .CLKOUT4_PHASE(CLKOUT4_PHASE),
        .CLKOUT5_DIVIDE(CLKOUT5_DIVIDE), .CLKOUT5_PHASE(CLKOUT5_PHASE)
    ) pll (
        .CLKIN1(CLKIN1), .CLKIN2(1'b0), .CLKINSEL(1'b1), .CLKFBIN(CLKFBIN), .RST(RST),
        .PWRDWN(PWRDWN), .DCLK(1'b0), .DEN(1'b0), .DWE(1'b0), .DADDR(7'h0), .DI(16'h0),
        .CLKOUT0(CLKOUT0), .CLKOUT1(CLKOUT1), .CLKOUT2(CLKOUT2), .CLKOUT3(CLKOUT3),
        .CLKOUT4(CLKOUT4), .CLKOUT5(CLKOUT5), .CLKFBOUT(CLKFBOUT), .LOCKED(LOCKED),
        .DO(), .DRDY()
    );
endmodule

// ---- MMCME2_BASE / MMCME2_ADV -----------------------------------------------
//
// Like the PLL, with fractional multiply/divide (CLKFBOUT_MULT_F,
// CLKOUT0_DIVIDE_F), seven outputs and inverted "B" outputs. Not modelled:
// dynamic phase shift (PS*), the DRP, CLKOUT4_CASCADE, spread spectrum.
module MMCME2_ADV #(
    parameter BANDWIDTH = "OPTIMIZED", parameter COMPENSATION = "ZHOLD",
    parameter STARTUP_WAIT = "FALSE", parameter CLKOUT4_CASCADE = "FALSE",
    parameter CLKFBOUT_USE_FINE_PS = "FALSE",
    parameter CLKOUT0_USE_FINE_PS = "FALSE", parameter CLKOUT1_USE_FINE_PS = "FALSE",
    parameter CLKOUT2_USE_FINE_PS = "FALSE", parameter CLKOUT3_USE_FINE_PS = "FALSE",
    parameter CLKOUT4_USE_FINE_PS = "FALSE", parameter CLKOUT5_USE_FINE_PS = "FALSE",
    parameter CLKOUT6_USE_FINE_PS = "FALSE",
    parameter SS_EN = "FALSE", parameter SS_MODE = "CENTER_HIGH", parameter integer SS_MOD_PERIOD = 10000,
    parameter real CLKIN1_PERIOD = 0.0, parameter real CLKIN2_PERIOD = 0.0,
    parameter integer DIVCLK_DIVIDE = 1, parameter real CLKFBOUT_MULT_F = 5.0,
    parameter real CLKFBOUT_PHASE = 0.0,
    parameter real CLKOUT0_DIVIDE_F = 1.0, parameter real CLKOUT0_PHASE = 0.0, parameter real CLKOUT0_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT1_DIVIDE = 1, parameter real CLKOUT1_PHASE = 0.0, parameter real CLKOUT1_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT2_DIVIDE = 1, parameter real CLKOUT2_PHASE = 0.0, parameter real CLKOUT2_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT3_DIVIDE = 1, parameter real CLKOUT3_PHASE = 0.0, parameter real CLKOUT3_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT4_DIVIDE = 1, parameter real CLKOUT4_PHASE = 0.0, parameter real CLKOUT4_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT5_DIVIDE = 1, parameter real CLKOUT5_PHASE = 0.0, parameter real CLKOUT5_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT6_DIVIDE = 1, parameter real CLKOUT6_PHASE = 0.0, parameter real CLKOUT6_DUTY_CYCLE = 0.5,
    parameter real REF_JITTER1 = 0.010, parameter real REF_JITTER2 = 0.010,
    parameter [0:0] IS_CLKINSEL_INVERTED = 1'b0, parameter [0:0] IS_PSEN_INVERTED = 1'b0,
    parameter [0:0] IS_PSINCDEC_INVERTED = 1'b0, parameter [0:0] IS_PWRDWN_INVERTED = 1'b0,
    parameter [0:0] IS_RST_INVERTED = 1'b0
) (
    input  wire CLKIN1, input wire CLKIN2, input wire CLKINSEL, input wire CLKFBIN,
    input  wire RST, input wire PWRDWN,
    input  wire PSCLK, input wire PSEN, input wire PSINCDEC,
    input  wire DCLK, input wire DEN, input wire DWE, input wire [6:0] DADDR, input wire [15:0] DI,
    output wire CLKOUT0, output wire CLKOUT0B, output wire CLKOUT1, output wire CLKOUT1B,
    output wire CLKOUT2, output wire CLKOUT2B, output wire CLKOUT3, output wire CLKOUT3B,
    output wire CLKOUT4, output wire CLKOUT5, output wire CLKOUT6,
    output wire CLKFBOUT, output wire CLKFBOUTB, output wire LOCKED,
    output wire [15:0] DO, output wire DRDY, output wire PSDONE,
    output wire CLKINSTOPPED, output wire CLKFBSTOPPED
);
    localparam real VCO_PS = CLKIN1_PERIOD * 1000.0 * DIVCLK_DIVIDE / CLKFBOUT_MULT_F;
    function integer half_ps(input real div);
        half_ps = (div <= 1.0) ? 0 : $rtoi(VCO_PS * div / 2.0 + 0.5);
    endfunction
    function integer delay_ps(input real div, input real phase);
        delay_ps = $rtoi(VCO_PS * div * phase / 360.0 + 0.5);
    endfunction

    wire       locked;
    wire [6:0] out;
    boardsim_lock lock (.clkin(CLKIN1), .rst(RST ^ IS_RST_INVERTED), .locked(locked));
    boardsim_clkgen #(
        .HALF0(half_ps(CLKOUT0_DIVIDE_F)), .HALF1(half_ps(CLKOUT1_DIVIDE)),
        .HALF2(half_ps(CLKOUT2_DIVIDE)),   .HALF3(half_ps(CLKOUT3_DIVIDE)),
        .HALF4(half_ps(CLKOUT4_DIVIDE)),   .HALF5(half_ps(CLKOUT5_DIVIDE)),
        .HALF6(half_ps(CLKOUT6_DIVIDE)),
        .DELAY0(delay_ps(CLKOUT0_DIVIDE_F, CLKOUT0_PHASE)), .DELAY1(delay_ps(CLKOUT1_DIVIDE, CLKOUT1_PHASE)),
        .DELAY2(delay_ps(CLKOUT2_DIVIDE, CLKOUT2_PHASE)),   .DELAY3(delay_ps(CLKOUT3_DIVIDE, CLKOUT3_PHASE)),
        .DELAY4(delay_ps(CLKOUT4_DIVIDE, CLKOUT4_PHASE)),   .DELAY5(delay_ps(CLKOUT5_DIVIDE, CLKOUT5_PHASE)),
        .DELAY6(delay_ps(CLKOUT6_DIVIDE, CLKOUT6_PHASE))
    ) gen (.run(locked), .clk_out(out));

    initial if (CLKIN1_PERIOD == 0.0)
        $display("%%Warning: MMCME2 %m: CLKIN1_PERIOD is not set, the simulated MMCM can't make clocks");

    assign {CLKOUT6, CLKOUT5, CLKOUT4, CLKOUT3, CLKOUT2, CLKOUT1, CLKOUT0} = out;
    assign CLKOUT0B = ~out[0] & locked;
    assign CLKOUT1B = ~out[1] & locked;
    assign CLKOUT2B = ~out[2] & locked;
    assign CLKOUT3B = ~out[3] & locked;
    assign CLKFBOUT = 1'b0;
    assign CLKFBOUTB = 1'b0;
    assign LOCKED = locked;
    assign DO = 16'h0;
    assign DRDY = 1'b0;
    assign PSDONE = 1'b0;
    assign CLKINSTOPPED = 1'b0;
    assign CLKFBSTOPPED = 1'b0;
endmodule

module MMCME2_BASE #(
    parameter BANDWIDTH = "OPTIMIZED", parameter STARTUP_WAIT = "FALSE",
    parameter CLKOUT4_CASCADE = "FALSE",
    parameter real CLKIN1_PERIOD = 0.0,
    parameter integer DIVCLK_DIVIDE = 1, parameter real CLKFBOUT_MULT_F = 5.0,
    parameter real CLKFBOUT_PHASE = 0.0,
    parameter real CLKOUT0_DIVIDE_F = 1.0, parameter real CLKOUT0_PHASE = 0.0, parameter real CLKOUT0_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT1_DIVIDE = 1, parameter real CLKOUT1_PHASE = 0.0, parameter real CLKOUT1_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT2_DIVIDE = 1, parameter real CLKOUT2_PHASE = 0.0, parameter real CLKOUT2_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT3_DIVIDE = 1, parameter real CLKOUT3_PHASE = 0.0, parameter real CLKOUT3_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT4_DIVIDE = 1, parameter real CLKOUT4_PHASE = 0.0, parameter real CLKOUT4_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT5_DIVIDE = 1, parameter real CLKOUT5_PHASE = 0.0, parameter real CLKOUT5_DUTY_CYCLE = 0.5,
    parameter integer CLKOUT6_DIVIDE = 1, parameter real CLKOUT6_PHASE = 0.0, parameter real CLKOUT6_DUTY_CYCLE = 0.5,
    parameter real REF_JITTER1 = 0.010
) (
    input  wire CLKIN1, input wire CLKFBIN, input wire RST, input wire PWRDWN,
    output wire CLKOUT0, output wire CLKOUT0B, output wire CLKOUT1, output wire CLKOUT1B,
    output wire CLKOUT2, output wire CLKOUT2B, output wire CLKOUT3, output wire CLKOUT3B,
    output wire CLKOUT4, output wire CLKOUT5, output wire CLKOUT6,
    output wire CLKFBOUT, output wire CLKFBOUTB, output wire LOCKED
);
    MMCME2_ADV #(
        .CLKIN1_PERIOD(CLKIN1_PERIOD), .DIVCLK_DIVIDE(DIVCLK_DIVIDE), .CLKFBOUT_MULT_F(CLKFBOUT_MULT_F),
        .CLKOUT0_DIVIDE_F(CLKOUT0_DIVIDE_F), .CLKOUT0_PHASE(CLKOUT0_PHASE),
        .CLKOUT1_DIVIDE(CLKOUT1_DIVIDE), .CLKOUT1_PHASE(CLKOUT1_PHASE),
        .CLKOUT2_DIVIDE(CLKOUT2_DIVIDE), .CLKOUT2_PHASE(CLKOUT2_PHASE),
        .CLKOUT3_DIVIDE(CLKOUT3_DIVIDE), .CLKOUT3_PHASE(CLKOUT3_PHASE),
        .CLKOUT4_DIVIDE(CLKOUT4_DIVIDE), .CLKOUT4_PHASE(CLKOUT4_PHASE),
        .CLKOUT5_DIVIDE(CLKOUT5_DIVIDE), .CLKOUT5_PHASE(CLKOUT5_PHASE),
        .CLKOUT6_DIVIDE(CLKOUT6_DIVIDE), .CLKOUT6_PHASE(CLKOUT6_PHASE)
    ) mmcm (
        .CLKIN1(CLKIN1), .CLKIN2(1'b0), .CLKINSEL(1'b1), .CLKFBIN(CLKFBIN), .RST(RST),
        .PWRDWN(PWRDWN), .PSCLK(1'b0), .PSEN(1'b0), .PSINCDEC(1'b0),
        .DCLK(1'b0), .DEN(1'b0), .DWE(1'b0), .DADDR(7'h0), .DI(16'h0),
        .CLKOUT0(CLKOUT0), .CLKOUT0B(CLKOUT0B), .CLKOUT1(CLKOUT1), .CLKOUT1B(CLKOUT1B),
        .CLKOUT2(CLKOUT2), .CLKOUT2B(CLKOUT2B), .CLKOUT3(CLKOUT3), .CLKOUT3B(CLKOUT3B),
        .CLKOUT4(CLKOUT4), .CLKOUT5(CLKOUT5), .CLKOUT6(CLKOUT6),
        .CLKFBOUT(CLKFBOUT), .CLKFBOUTB(CLKFBOUTB), .LOCKED(LOCKED),
        .DO(), .DRDY(), .PSDONE(), .CLKINSTOPPED(), .CLKFBSTOPPED()
    );
endmodule

// ---- ODDR: two bits per clock out of one pin ---------------------------------
//
// OPPOSITE_EDGE: D1 is captured and sent on the rising edge, D2 on the falling.
// SAME_EDGE (and SAME_EDGE_PIPELINED, treated alike): both are captured on the
// rising edge; D1 goes out then, D2 half a clock later.
module ODDR #(
    parameter DDR_CLK_EDGE = "OPPOSITE_EDGE", parameter [0:0] INIT = 1'b0,
    parameter SRTYPE = "SYNC",
    parameter [0:0] IS_C_INVERTED = 1'b0, parameter [0:0] IS_D1_INVERTED = 1'b0,
    parameter [0:0] IS_D2_INVERTED = 1'b0
) (
    output wire Q, input wire C, input wire CE, input wire D1, input wire D2,
    input wire R, input wire S
);
    reg q_rise = INIT, q_fall = INIT, d2_held = INIT;
    always @(posedge C)
        if (R)       begin q_rise <= 1'b0; d2_held <= 1'b0; end
        else if (S)  begin q_rise <= 1'b1; d2_held <= 1'b1; end
        else if (CE) begin q_rise <= D1 ^ IS_D1_INVERTED; d2_held <= D2 ^ IS_D2_INVERTED; end
    always @(negedge C)
        if (R)       q_fall <= 1'b0;
        else if (S)  q_fall <= 1'b1;
        else if (CE) q_fall <= (DDR_CLK_EDGE == "OPPOSITE_EDGE") ? (D2 ^ IS_D2_INVERTED) : d2_held;
    assign Q = C ? q_rise : q_fall;
endmodule

// ---- IDDR: two bits per clock into the fabric ---------------------------------
//
// D is sampled on both edges. OPPOSITE_EDGE: Q1 appears on the rising edge, Q2
// on the falling one. SAME_EDGE: both change on the rising edge, Q2 being the
// sample from half a clock before Q1's. SAME_EDGE_PIPELINED: both on the
// rising edge, Q2 being the sample from half a clock *after* Q1's.
module IDDR #(
    parameter DDR_CLK_EDGE = "OPPOSITE_EDGE",
    parameter [0:0] INIT_Q1 = 1'b0, parameter [0:0] INIT_Q2 = 1'b0,
    parameter SRTYPE = "SYNC",
    parameter [0:0] IS_C_INVERTED = 1'b0, parameter [0:0] IS_D_INVERTED = 1'b0
) (
    output wire Q1, output wire Q2, input wire C, input wire CE, input wire D,
    input wire R, input wire S
);
    reg rise = INIT_Q1, fall = INIT_Q2, rise_held = INIT_Q1, fall_held = INIT_Q2;
    always @(posedge C)
        if (R)       begin rise <= 1'b0; rise_held <= 1'b0; fall_held <= 1'b0; end
        else if (S)  begin rise <= 1'b1; rise_held <= 1'b1; fall_held <= 1'b1; end
        else if (CE) begin rise <= D ^ IS_D_INVERTED; rise_held <= rise; fall_held <= fall; end
    always @(negedge C)
        if (R)       fall <= 1'b0;
        else if (S)  fall <= 1'b1;
        else if (CE) fall <= D ^ IS_D_INVERTED;
    assign Q1 = (DDR_CLK_EDGE == "SAME_EDGE_PIPELINED") ? rise_held : rise;
    assign Q2 = (DDR_CLK_EDGE == "OPPOSITE_EDGE") ? fall : fall_held;
endmodule

// ---- IDELAYE2 / IDELAYCTRL: an adjustable delay behind an input pin ------------
//
// Delays the signal by 0-31 steps of 1/(64 * REFCLK_FREQUENCY): 78 ps at 200
// MHz. Modelled: IDELAY_TYPE FIXED, VARIABLE and VAR_LOAD. Not modelled: the
// ~0.6 ns every signal takes even at step 0, and the pipeline register.
module IDELAYE2 #(
    parameter CINVCTRL_SEL = "FALSE", parameter DELAY_SRC = "IDATAIN",
    parameter HIGH_PERFORMANCE_MODE = "FALSE", parameter IDELAY_TYPE = "FIXED",
    parameter integer IDELAY_VALUE = 0, parameter PIPE_SEL = "FALSE",
    parameter real REFCLK_FREQUENCY = 200.0, parameter SIGNAL_PATTERN = "DATA",
    parameter [0:0] IS_C_INVERTED = 1'b0, parameter [0:0] IS_DATAIN_INVERTED = 1'b0,
    parameter [0:0] IS_IDATAIN_INVERTED = 1'b0
) (
    output wire [4:0] CNTVALUEOUT, output reg DATAOUT = 1'b0,
    input  wire C, input wire CE, input wire CINVCTRL, input wire [4:0] CNTVALUEIN,
    input  wire DATAIN, input wire IDATAIN, input wire INC, input wire LD,
    input  wire LDPIPEEN, input wire REGRST
);
    reg [4:0] tap = IDELAY_VALUE;
    always @(posedge C)
        if (LD)      tap <= (IDELAY_TYPE == "VAR_LOAD") ? CNTVALUEIN : IDELAY_VALUE;
        else if (CE && IDELAY_TYPE != "FIXED") tap <= INC ? tap + 1'b1 : tap - 1'b1;
    assign CNTVALUEOUT = tap;

    localparam real STEP_PS = 1.0e6 / (64.0 * REFCLK_FREQUENCY);
    wire source = (DELAY_SRC == "DATAIN") ? DATAIN ^ IS_DATAIN_INVERTED : IDATAIN ^ IS_IDATAIN_INVERTED;
    // An edge that enters now comes out tap * STEP_PS later, and edges behind
    // it can already be on their way (a "transport" delay).
    always @(source) DATAOUT <= #($rtoi(tap * STEP_PS)) source;
endmodule

module IDELAYCTRL (output reg RDY = 1'b0, input wire REFCLK, input wire RST);
    always @(posedge REFCLK) RDY <= ~RST;
endmodule

// ---- OSERDESE2: parallel word in on CLKDIV, bits out on CLK ------------------
//
// Each CLKDIV rising edge captures D1..D8 (plus SHIFTIN1/2 from a SLAVE when
// DATA_WIDTH is 10). The bits then leave on OQ one per CLK edge in DDR mode
// (both edges) or one per rising edge in SDR mode, D1 first.
//
// Width expansion (DATA_WIDTH = 10): the SLAVE's D3 and D4 carry bits 9 and
// 10 of the word and reach the MASTER through SHIFTOUT1/2 -> SHIFTIN1/2. The
// model passes them straight through, so the MASTER sees all 10 bits at once.
//
// Latency: the real block takes a few CLK cycles from capture to pin; the
// model outputs the word captured on the previous CLKDIV edge. Bits that
// leave together on the chip leave together here, which is what matters.
module OSERDESE2 #(
    parameter DATA_RATE_OQ = "DDR", parameter DATA_RATE_TQ = "DDR",
    parameter integer DATA_WIDTH = 4, parameter integer TRISTATE_WIDTH = 4,
    parameter [0:0] INIT_OQ = 1'b0, parameter [0:0] INIT_TQ = 1'b0,
    parameter SERDES_MODE = "MASTER",
    parameter [0:0] SRVAL_OQ = 1'b0, parameter [0:0] SRVAL_TQ = 1'b0,
    parameter TBYTE_CTL = "FALSE", parameter TBYTE_SRC = "FALSE",
    parameter [0:0] IS_CLKDIV_INVERTED = 1'b0, parameter [0:0] IS_CLK_INVERTED = 1'b0,
    parameter [0:0] IS_D1_INVERTED = 1'b0, parameter [0:0] IS_D2_INVERTED = 1'b0,
    parameter [0:0] IS_D3_INVERTED = 1'b0, parameter [0:0] IS_D4_INVERTED = 1'b0,
    parameter [0:0] IS_D5_INVERTED = 1'b0, parameter [0:0] IS_D6_INVERTED = 1'b0,
    parameter [0:0] IS_D7_INVERTED = 1'b0, parameter [0:0] IS_D8_INVERTED = 1'b0,
    parameter [0:0] IS_T1_INVERTED = 1'b0, parameter [0:0] IS_T2_INVERTED = 1'b0,
    parameter [0:0] IS_T3_INVERTED = 1'b0, parameter [0:0] IS_T4_INVERTED = 1'b0
) (
    output reg  OQ = INIT_OQ, output wire OFB, output wire TQ, output wire TFB,
    output wire SHIFTOUT1, output wire SHIFTOUT2, output wire TBYTEOUT,
    input  wire CLK, input wire CLKDIV,
    input  wire D1, input wire D2, input wire D3, input wire D4,
    input  wire D5, input wire D6, input wire D7, input wire D8,
    input  wire TCE, input wire OCE, input wire TBYTEIN, input wire RST,
    input  wire SHIFTIN1, input wire SHIFTIN2,
    input  wire T1, input wire T2, input wire T3, input wire T4
);
    localparam IS_SLAVE = (SERDES_MODE == "SLAVE");
    localparam integer BITS_PER_CLK = (DATA_RATE_OQ == "DDR") ? 2 : 1;

    // The SLAVE's only job in width expansion: hand D3/D4 to the MASTER.
    assign SHIFTOUT1 = D3;
    assign SHIFTOUT2 = D4;

    // Words are written into `word` on CLKDIV; the bit pointer `pos` walks
    // through it on every CLK edge and picks up the next word when it wraps.
    reg [9:0] captured = 10'b0;   // most recent word from the D pins
    reg [9:0] word = 10'b0;       // the word being sent
    integer   pos = 0;

    always @(posedge CLKDIV)
        captured <= {SHIFTIN2, SHIFTIN1, D8, D7, D6, D5, D4, D3, D2, D1};

    task automatic send_bit;
        begin
            if (RST) begin
                OQ  <= SRVAL_OQ;
                pos <= 0;
            end else if (OCE && !IS_SLAVE) begin
                // pos == 0 starts a new word, so take it from `captured`
                OQ  <= (pos == 0) ? captured[0] : word[pos];
                if (pos == 0) word <= captured;
                pos <= (pos == DATA_WIDTH - 1) ? 0 : pos + 1;
            end
        end
    endtask

    always @(posedge CLK) send_bit();
    always @(negedge CLK) if (BITS_PER_CLK == 2) send_bit();

    assign OFB = OQ;
    assign TQ = 1'b0;
    assign TFB = 1'b0;
    assign TBYTEOUT = 1'b0;
endmodule
