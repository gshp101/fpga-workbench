// Checker for lesson 2: tries every combination of switches and buttons.
`timescale 1ns/1ps
module tb;
    `include "check.svh"

    logic [1:0] sw;
    logic [3:0] btn;
    wire  [3:0] led;
    logic [3:0] want;

    gates dut (.sw(sw), .btn(btn), .led(led));

    initial begin
        test("every combination of SW0-SW1 and BTN0-BTN3 (64 in all)");
        for (int i = 0; i < 64; i++) begin
            {btn, sw} = i[5:0];
            #1;
            want = {btn == 4'b1111, btn[0] != btn[1], btn[0] || btn[1], btn[0] && btn[1]};
            if (sw[0]) want = ~want;
            check(led == want,
                  $sformatf("with SW1..0=%b BTN3..0=%b, LD3..0 should be %b, got %b%s",
                            sw, btn, want, led,
                            opt((led ^ want) == 4'b1111, " (all inverted: check SW0)")));
        end
        done();
    end
endmodule
