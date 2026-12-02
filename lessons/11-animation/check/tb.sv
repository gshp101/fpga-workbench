// Checker for lesson 11: sends frame pulses (and some pauses and resets)
// and follows the box with its own model. Two sizes and speeds are tried.
`timescale 1ns/1ps
module tb;
    `include "check.svh"

    logic clk = 0;
    always #5 clk = ~clk;

    logic reset = 1, frame = 0, pause = 0;
    wire [9:0] ax, ay, bx, by;

    // A: the defaults. B: an odd speed and size, starting off the even grid.
    bouncer a (.clk(clk), .reset(reset), .frame(frame), .pause(pause), .box_x(ax), .box_y(ay));
    bouncer #(.SIZE(50), .SPEED(7), .START_X(301), .START_Y(13)) b (
        .clk(clk), .reset(reset), .frame(frame), .pause(pause), .box_x(bx), .box_y(by));

    // The model of one box.
    typedef struct { int x, y, right, down, size, speed, sx, sy; } box_t;
    box_t ma, mb;

    function automatic void model_reset(ref box_t m);
        m.x = m.sx; m.y = m.sy; m.right = 1; m.down = 1;
    endfunction

    function automatic void model_step(ref box_t m);
        int max_x = 640 - m.size, max_y = 480 - m.size;
        if (m.right) begin
            if (m.x + m.speed >= max_x) begin m.x = max_x; m.right = 0; end else m.x += m.speed;
        end else begin
            if (m.x <= m.speed) begin m.x = 0; m.right = 1; end else m.x -= m.speed;
        end
        if (m.down) begin
            if (m.y + m.speed >= max_y) begin m.y = max_y; m.down = 0; end else m.y += m.speed;
        end else begin
            if (m.y <= m.speed) begin m.y = 0; m.down = 1; end else m.y -= m.speed;
        end
    endfunction

    string what;
    int bad = 0;

    task automatic compare(input string when);
        if (ax != ma.x || ay != ma.y) begin
            if (bad++ < 4)
                fail($sformatf("%s: the box (SIZE 32, SPEED 2) should be at %0d,%0d, it's at %0d,%0d", when, ma.x, ma.y, ax, ay));
            else failed();
        end else passed();
        if (bx != mb.x || by != mb.y) begin
            if (bad++ < 4)
                fail($sformatf("%s: the box with SIZE 50, SPEED 7, starting at 301,13 should be at %0d,%0d, it's at %0d,%0d", when, mb.x, mb.y, bx, by));
            else failed();
        end else passed();
    endtask

    // One frame: a pulse, then 20 quiet clocks (where nothing may change).
    task automatic one_frame(input int n);
        @(posedge clk); #1;
        frame = 1;
        @(posedge clk); #1;
        frame = 0;
        if (!pause && !reset) begin model_step(ma); model_step(mb); end
        what = $sformatf("after frame %0d", n);
        if (pause) what = {what, " (paused)"};
        if (reset) what = {what, " (reset = 1)"};
        compare(what);
        repeat (20) @(posedge clk);
        #1;
        compare($sformatf("20 clocks after frame %0d (it should only move when frame = 1)", n));
    endtask

    initial begin
        ma = '{0, 0, 1, 1, 32, 2, 100, 50};
        mb = '{0, 0, 1, 1, 50, 7, 301, 13};
        model_reset(ma); model_reset(mb);
        repeat (3) @(posedge clk);
        #1;
        test("reset puts the box at the start");
        compare("during reset");
        test("reset holds it still, even with frame pulses");
        one_frame(0);
        reset = 0;

        test("bouncing for 1500 frames");
        model_reset(ma); model_reset(mb);
        compare("after reset");
        for (int i = 1; i <= 1500; i++) begin
            pause = (i % 97 >= 90);     // now and then, pause for a few frames
            one_frame(i);
            if (bad > 8) break;
        end
        pause = 0;

        test("reset in the middle");
        @(posedge clk); #1; reset = 1;
        @(posedge clk); #1; reset = 0;
        model_reset(ma); model_reset(mb);
        compare("after a reset");
        for (int i = 1; i <= 300; i++) one_frame(i);
        done();
    end

    initial begin
        #10000000;
        fail("timed out");
        done();
    end
endmodule
