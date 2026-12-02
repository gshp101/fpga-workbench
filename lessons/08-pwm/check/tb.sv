// Checker for lesson 8: sets duties and counts how many cycles `out` is high.
`timescale 1ns/1ps
module tb;
    `include "check.svh"

    logic clk = 0;
    always #5 clk = ~clk;

    logic [7:0] duty = 0;
    wire        out;
    pwm dut (.clk(clk), .duty(duty), .out(out));

    logic [3:0] duty4 = 0;
    wire        out4;
    pwm #(.WIDTH(4)) dut4 (.clk(clk), .duty(duty4), .out(out4));

    int duties[] = '{0, 1, 2, 17, 64, 128, 200, 254, 255};

    task automatic count_high(input int cycles, output int highs, output int pulses, input bit narrow);
        logic last;
        highs = 0;
        pulses = 0;
        last = narrow ? out4 : out;
        repeat (cycles) begin
            @(negedge clk);
            if (narrow ? out4 : out) highs++;
            if ((narrow ? out4 : out) && !last) pulses++;
            last = narrow ? out4 : out;
        end
    endtask

    int highs, pulses;

    initial begin
        test("WIDTH = 8: out is high for `duty` cycles out of every 256");
        foreach (duties[i]) begin
            duty = 8'(duties[i]);
            repeat (512) @(posedge clk);       // let it settle on the new duty
            for (int period = 0; period < 3; period++) begin
                count_high(256, highs, pulses, 0);
                check(highs == duties[i],
                      $sformatf("with duty = %0d, out should be high %0d cycles out of 256; it was high %0d",
                                duties[i], duties[i], highs));
            end
            count_high(256 * 4, highs, pulses, 0);
            if (duties[i] != 0)
                check(pulses >= 3 && pulses <= 5,
                      $sformatf("with duty = %0d, out should switch on about once every 256 cycles; it switched on %0d times in 1024 cycles",
                                duties[i], pulses));
        end

        test("WIDTH = 4: out is high for `duty` cycles out of every 16");
        for (int d = 0; d < 16; d++) begin
            duty4 = 4'(d);
            repeat (40) @(posedge clk);
            count_high(16 * 4, highs, pulses, 1);
            check(highs == d * 4,
                  $sformatf("with WIDTH = 4 and duty = %0d, out should be high %0d cycles out of 64; it was high %0d (does your counter use WIDTH?)",
                            d, d * 4, highs));
        end
        done();
    end

    initial begin
        #10000000;
        fail("timed out");
        done();
    end
endmodule
