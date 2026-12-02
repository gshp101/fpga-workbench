// Checker for lesson 6: feeds the debouncer bouncy signals.
// It uses STABLE_CYCLES = 16 so the test is quick.
`timescale 1ns/1ps
module tb;
    `include "check.svh"

    localparam STABLE = 16;

    logic clk = 0;
    always #5 clk = ~clk;

    // The debouncer on its own
    logic in = 0;
    wire  out;
    debounce #(.STABLE_CYCLES(STABLE)) dut (.clk(clk), .in(in), .out(out));

    // The whole press counter, with bouncy buttons
    logic [3:0] btn = 0;
    wire  [3:0] led;
    debounced_counter #(.DEBOUNCE_CYCLES(STABLE)) counter (.clk(clk), .btn(btn), .led(led));

    task automatic cycles(input int n);
        repeat (n) @(posedge clk);
        #2;
    endtask

    // Set `in` to v and count the cycles until `out` follows (give up after 200).
    task automatic step_and_time(input logic v, output int took);
        in = v;
        took = 0;
        while (out != v && took < 200) begin
            cycles(1);
            took++;
        end
    endtask

    // A bouncy press: `n` short blips, then held.
    task automatic bounce_to(input logic v, input int blips);
        for (int i = 0; i < blips; i++) begin
            in = v;  cycles(1 + i % 4);
            in = !v; cycles(1 + (i * 3) % 5);
        end
        in = v;
    endtask

    int took, changes;
    logic last;

    initial begin
        cycles(4);
        test("out starts at 0");
        check(out == 0, $sformatf("out should start at 0, got %b", out));

        test("a clean change gets through after about STABLE_CYCLES cycles");
        step_and_time(1, took);
        check(out == 1, "out never went to 1 after in went to 1 and stayed there");
        check(took >= STABLE - 1, $sformatf("out followed in after only %0d cycles; it should wait about STABLE_CYCLES = %0d (is it just a wire?)", took, STABLE));
        check(took <= STABLE + 4, $sformatf("out took %0d cycles to follow in; it should take about STABLE_CYCLES = %0d", took, STABLE));
        cycles(5);
        step_and_time(0, took);
        check(out == 0, "out never went back to 0 after in went to 0 and stayed there");
        check(took >= STABLE - 1 && took <= STABLE + 4,
              $sformatf("releasing: out took %0d cycles to follow in; it should take about %0d", took, STABLE));

        test("short blips are ignored");
        cycles(30);
        changes = 0;
        last = out;
        for (int len = 1; len < STABLE - 4; len++) begin
            in = 1; cycles(len);
            in = 0; cycles(len + 3);
            if (out != last) changes++;
            last = out;
        end
        cycles(STABLE + 5);
        if (out != last) changes++;
        check(changes == 0, $sformatf("out changed %0d times during blips shorter than STABLE_CYCLES; it shouldn't change at all", changes));
        check(out == 0, "out should still be 0 after the blips");

        test("a bouncy press changes out exactly once");
        changes = 0;
        last = out;
        fork
            begin bounce_to(1, 6); cycles(STABLE * 3); end
            begin
                repeat (STABLE * 6) begin
                    @(negedge clk);
                    if (out != last) changes++;
                    last = out;
                end
            end
        join
        check(out == 1, "after bouncing and then staying at 1, out should be 1");
        check(changes == 1, $sformatf("out should change once during a bouncy press, it changed %0d times", changes));

        test("the press counter counts bouncy presses once each");
        for (int p = 1; p <= 3; p++) begin
            for (int i = 0; i < 5; i++) begin
                btn[0] = 1; cycles(1 + i % 3);
                btn[0] = 0; cycles(1 + i % 2);
            end
            btn[0] = 1; cycles(STABLE * 3);
            for (int i = 0; i < 4; i++) begin
                btn[0] = 0; cycles(1 + i % 2);
                btn[0] = 1; cycles(1);
            end
            btn[0] = 0; cycles(STABLE * 3);
            check(led == 4'(p), $sformatf("after %0d bouncy presses of BTN0 the LEDs should show %0d, got %0d", p, p, led));
        end
        done();
    end

    initial begin
        #2000000;
        fail("timed out");
        done();
    end
endmodule
