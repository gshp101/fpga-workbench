// Checker for lesson 3: tries every combination of switches and buttons.
`timescale 1ns/1ps
module tb;
    `include "check.svh"

    logic [1:0] sw;
    logic [3:0] btn;
    wire  [3:0] led;
    wire  [5:0] rgb;
    logic [3:0] want_led;
    logic [2:0] want_rgb;
    string names[8] = '{"off", "red", "green", "yellow", "blue", "magenta", "cyan", "white"};

    chooser dut (.sw(sw), .btn(btn), .led(led), .rgb(rgb));

    initial begin
        test("LEDs for every combination of switches and buttons");
        for (int i = 0; i < 64; i++) begin
            {btn, sw} = i[5:0];
            #1;
            want_led = btn[0] ? 4'b1111 : (4'b0001 << sw);
            check(led == want_led,
                  $sformatf("with SW1..0=%b BTN0=%b, LD3..0 should be %b, got %b",
                            sw, btn[0], want_led, led));
        end
        test("LD4's colour and LD5 for every combination");
        for (int i = 0; i < 64; i++) begin
            {btn, sw} = i[5:0];
            #1;
            want_rgb = sw == 0 ? 3'b001 : sw == 1 ? 3'b010 : sw == 2 ? 3'b100 : 3'b111;
            check(rgb[2:0] == want_rgb,
                  $sformatf("with SW1..0=%b, LD4 should be %s, got %s (rgb[2:0] = %b)",
                            sw, names[want_rgb], names[rgb[2:0]], rgb[2:0]));
            check(rgb[5:3] == 0, $sformatf("LD5 should be off, got rgb[5:3] = %b", rgb[5:3]));
        end
        done();
    end
endmodule
