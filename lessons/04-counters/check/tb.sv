// Checker for lesson 4: runs the ticker with a tiny clock (CLK_HZ = 40, so
// one tick = 10 cycles) and looks at the LEDs in the middle of each tick.
`timescale 1ns/1ps
module tb;
    `include "check.svh"

    localparam CLK_HZ = 40;
    localparam TICKS  = CLK_HZ / 4;     // 10

    logic clk = 0;
    wire [3:0] led;

    ticker #(.CLK_HZ(CLK_HZ)) dut (.clk(clk), .led(led));

    always #5 clk = ~clk;               // the testbench's clock: 10 ns period

    task automatic edges(input int n);
        repeat (n) @(posedge clk);
        #1;                             // let the new values settle before looking
    endtask

    initial begin
        test("led starts at 0");
        #1;
        check(led == 0, $sformatf("before the first clock edge led should be 0000, got %b", led));

        test("led goes up by 1 every TICKS clock cycles, and wraps after 15");
        edges(TICKS / 2);
        for (int n = 0; n < 40; n++) begin
            check(led == n % 16,
                  $sformatf("after %0d clock cycles (%0d ticks of %0d cycles) led should be %b, got %b%s",
                            n * TICKS + TICKS / 2, n, TICKS, 4'(n % 16), led,
                            opt(led == 0 && n > 0, " (is the count stuck?)")));
            edges(TICKS);
        end

        test("the count changes exactly once per tick");
        begin
            int changes;
            logic [3:0] last;
            changes = 0;
            last = led;
            for (int i = 0; i < TICKS * 8; i++) begin
                edges(1);
                if (led != last) changes++;
                last = led;
            end
            check(changes == 8, $sformatf("in %0d cycles (8 ticks) led should change 8 times, it changed %0d times",
                                          TICKS * 8, changes));
        end
        done();
    end

    initial begin
        #100000;
        fail("timed out");
        done();
    end
endmodule
