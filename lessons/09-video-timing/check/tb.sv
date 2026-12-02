// Checker for lesson 9: runs two whole frames (840,000 pixel clocks) and
// compares every output on every clock with the 640x480 @ 60 Hz standard.
`timescale 1ns/1ps
module tb;
    `include "check.svh"

    logic clk = 0;
    logic reset = 1;
    wire [9:0] x, y;
    wire de, hsync, vsync;

    video_timing dut (.clk(clk), .reset(reset), .x(x), .y(y), .de(de), .hsync(hsync), .vsync(vsync));

    always #20 clk = ~clk;      // 25 MHz

    int ex, ey;                 // where we should be
    int bad_x = 0, bad_de = 0, bad_h = 0, bad_v = 0;
    int de_count, hs_count, vs_lines;
    logic want_de, want_h, want_v;

    initial begin
        repeat (3) @(posedge clk);
        #1;
        test("reset puts x and y at 0");
        check(x == 0 && y == 0, $sformatf("while reset is 1, x and y should be 0, got x=%0d y=%0d", x, y));
        reset = 0;

        test("x, y, de, hsync and vsync on every clock of two frames");
        ex = 0; ey = 0;
        de_count = 0; hs_count = 0; vs_lines = 0;
        for (int i = 0; i < 2 * 800 * 525; i++) begin
            want_de = ex < 640 && ey < 480;
            want_h  = !(ex >= 656 && ex < 752);
            want_v  = !(ey >= 490 && ey < 492);
            if (x != ex || y != ey) begin
                if (bad_x < 3)
                    fail($sformatf("pixel clock %0d after reset: x,y should be %0d,%0d, got %0d,%0d",
                                   i, ex, ey, x, y));
                else
                    failed();
                bad_x++;
                if (bad_x == 3) begin
                    fail("(x and y are wrong; fix them first, the other checks depend on them)");
                    done();
                end
            end else passed();
            if (de != want_de) begin
                if (bad_de++ >= 2) failed(); else fail($sformatf("at x=%0d y=%0d de should be %0d, got %0d", ex, ey, want_de, de));
            end else passed();
            if (hsync != want_h) begin
                if (bad_h++ >= 2) failed(); else fail($sformatf("at x=%0d y=%0d hsync should be %0d, got %0d (the pulse is x = 656..751, active low)", ex, ey, want_h, hsync));
            end else passed();
            if (vsync != want_v) begin
                if (bad_v++ >= 2) failed(); else fail($sformatf("at x=%0d y=%0d vsync should be %0d, got %0d (the pulse is lines 490 and 491, active low)", ex, ey, want_v, vsync));
            end else passed();
            if (i < 800 * 525) begin
                de_count += de;
                hs_count += !hsync;
                if (ex == 0) vs_lines += !vsync;
            end
            @(posedge clk);
            #1;
            ex++;
            if (ex == 800) begin
                ex = 0;
                ey = (ey == 524) ? 0 : ey + 1;
            end
        end

        test("totals for one frame");
        check(de_count == 640 * 480, $sformatf("one frame should have 307200 visible pixels (de = 1), got %0d", de_count));
        check(hs_count == 96 * 525, $sformatf("one frame should have 525 hsync pulses of 96 pixels = %0d clocks with hsync = 0, got %0d", 96 * 525, hs_count));
        check(vs_lines == 2, $sformatf("one frame should have vsync = 0 for 2 lines, got %0d", vs_lines));

        test("reset in the middle of a frame");
        repeat (1234) @(posedge clk);
        #1; reset = 1;
        @(posedge clk); #1;
        check(x == 0 && y == 0, $sformatf("one clock after reset went to 1, x and y should be 0, got x=%0d y=%0d", x, y));
        done();
    end
endmodule
