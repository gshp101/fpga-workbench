`default_nettype none
`timescale 1ns/1ps

// Simulation test for tmds_encoder.v and video_timing.v (no FPGA needed).
//
//   cd sim && iverilog -o tb tb_tmds.v ../tmds_encoder.v ../video_timing.v && vvp tb
//
// 1. Feeds 100,000 random bytes to the encoder, decodes every symbol the way
//    a monitor would, and checks the byte comes back, and that the running
//    balance of 1s and 0s on the wire never drifts far from zero.
// 2. Checks the four control symbols.
// 3. Runs the timing generator for one frame and counts visible pixels,
//    hsync pulses and vsync lines.
module tb;
    reg clk = 0;
    always #20 clk = ~clk;          // 25 MHz

    reg        reset = 1;
    reg  [7:0] data  = 0;
    reg        de    = 0;
    reg  [1:0] ctrl  = 0;
    wire [9:0] tmds;

    tmds_encoder dut (.clk(clk), .reset(reset), .data(data), .de(de), .ctrl(ctrl), .tmds(tmds));

    // What a DVI receiver does: undo the inversion, then undo XOR/XNOR.
    function [7:0] decode(input [9:0] s);
        reg [7:0] d; integer i;
        begin
            d = s[9] ? ~s[7:0] : s[7:0];
            decode[0] = d[0];
            for (i = 1; i < 8; i = i + 1)
                decode[i] = s[8] ? (d[i] ^ d[i-1]) : ~(d[i] ^ d[i-1]);
        end
    endfunction

    function integer ones10(input [9:0] s);
        integer i; begin ones10 = 0; for (i = 0; i < 10; i = i + 1) ones10 = ones10 + s[i]; end
    endfunction

    integer n, errors = 0, balance = 0, worst = 0;
    reg [7:0] sent;

    // timing generator under test
    reg        treset = 1;
    wire [9:0] x, y;
    wire       tde, hs, vs;
    video_timing vt (.clk(clk), .reset(treset), .x(x), .y(y), .de(tde), .hsync(hs), .vsync(vs));
    integer visible = 0, hs_falls = 0, vs_low = 0; reg hs_prev = 1;

    initial begin
        @(posedge clk); @(posedge clk); reset <= 0; de <= 1;
        // --- 1. random data round trip ---
        for (n = 0; n < 100000; n = n + 1) begin
            sent = $random;
            data <= sent;
            @(posedge clk); #1;
            if (decode(tmds) !== sent) begin
                errors = errors + 1;
                if (errors < 5) $display("MISMATCH sent %h got %h (symbol %b)", sent, decode(tmds), tmds);
            end
            balance = balance + 2 * ones10(tmds) - 10;
            if (balance > worst) worst = balance;
            if (-balance > worst) worst = -balance;
        end
        $display("data round trip: %0d errors in 100000, worst running disparity %0d bits", errors, worst);
        if (worst > 20) errors = errors + 1;

        // --- 2. control symbols ---
        de <= 0;
        ctrl <= 2'b00; @(posedge clk); #1 if (tmds !== 10'b1101010100) errors = errors + 1;
        ctrl <= 2'b01; @(posedge clk); #1 if (tmds !== 10'b0010101011) errors = errors + 1;
        ctrl <= 2'b10; @(posedge clk); #1 if (tmds !== 10'b0101010100) errors = errors + 1;
        ctrl <= 2'b11; @(posedge clk); #1 if (tmds !== 10'b1010101011) errors = errors + 1;

        // --- 3. one frame of timing ---
        treset <= 0;
        for (n = 0; n < 800 * 525; n = n + 1) begin
            @(posedge clk); #1;
            if (tde) visible = visible + 1;
            if (hs_prev && !hs) hs_falls = hs_falls + 1;
            hs_prev = hs;
            if (!vs) vs_low = vs_low + 1;
        end
        $display("one frame: %0d visible pixels (want 307200), %0d hsync pulses (want 525), vsync low for %0d clocks (want 1600)",
                 visible, hs_falls, vs_low);
        if (visible != 307200 || hs_falls != 525 || vs_low != 1600) errors = errors + 1;

        if (errors == 0) $display("PASS"); else $display("FAIL (%0d)", errors);
        $finish;
    end
endmodule
