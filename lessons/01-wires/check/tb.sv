// Checker for lesson 1: tries every combination of switches and buttons.
`timescale 1ns/1ps
module tb;
    `include "check.svh"

    logic [1:0] sw;
    logic [3:0] btn;
    wire  [3:0] led;

    wires dut (.sw(sw), .btn(btn), .led(led));

    initial begin
        test("every combination of SW0-SW1 and BTN0-BTN3 (64 in all)");
        for (int i = 0; i < 64; i++) begin
            {btn, sw} = i[5:0];
            #1;
            check(led == {btn[3:2], sw},
                  $sformatf("with SW1..0=%b BTN3..0=%b, LD3..0 should be %b, got %b",
                            sw, btn, {btn[3:2], sw}, led));
        end
        done();
    end
endmodule
