// Checker for lesson 5: presses buttons (cleanly, no bouncing) and reads
// the LEDs after each press.
`timescale 1ns/1ps
module tb;
    `include "check.svh"

    logic clk = 0;
    logic [3:0] btn = 0;
    wire  [3:0] led;

    press_counter dut (.clk(clk), .btn(btn), .led(led));

    always #5 clk = ~clk;

    // Hold button b for `hold` clock cycles, then release it and wait 20.
    // The changes happen a little after a clock edge, like a real finger:
    // never exactly on one.
    task automatic press(input int b, input int hold = 20);
        @(posedge clk); #2;
        btn[b] = 1;
        repeat (hold) @(posedge clk);
        #3;
        btn[b] = 0;
        repeat (20) @(posedge clk);
        #1;
    endtask

    task automatic expect_count(input int want, input string after);
        check(led == 4'(want), $sformatf("after %s the LEDs should show %0d (%b), got %0d (%b)",
                                         after, want, 4'(want), led, led));
    endtask

    initial begin
        repeat (5) @(posedge clk);
        #1;
        test("starts at 0");
        expect_count(0, "power-up");

        test("BTN0 adds one per press");
        for (int i = 1; i <= 5; i++) begin
            press(0);
            expect_count(i, $sformatf("%0d presses of BTN0", i));
        end

        test("holding BTN0 down counts once");
        press(0, 500);
        expect_count(6, "holding BTN0 for 500 cycles (should count as 1 press)");

        test("BTN1 subtracts one per press");
        press(1);
        press(1);
        expect_count(4, "two presses of BTN1");

        test("BTN3 resets to 0");
        press(3);
        expect_count(0, "pressing BTN3");

        test("0 - 1 wraps to 15");
        press(1);
        expect_count(15, "BTN1 at 0");
        press(0);
        expect_count(0, "BTN0 at 15");

        test("BTN3 held: stays 0 even when BTN0 is pressed");
        press(0);
        press(0);
        @(posedge clk); #2;
        btn[3] = 1;
        repeat (10) @(posedge clk);
        press(0);
        expect_count(0, "pressing BTN0 while BTN3 is held");
        btn[3] = 0;
        repeat (10) @(posedge clk);
        press(0);
        expect_count(1, "releasing BTN3, then one press of BTN0");

        test("a quick 3-cycle tap counts");
        press(0, 3);
        expect_count(2, "a 3-cycle tap of BTN0");
        done();
    end

    initial begin
        #1000000;
        fail("timed out");
        done();
    end
endmodule
