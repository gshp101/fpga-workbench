// Checker for lesson 10: asks pattern.v for every visible pixel of each of
// the four pictures and compares it with the description.
`timescale 1ns/1ps
module tb;
    `include "check.svh"

    logic [9:0] x, y;
    logic [1:0] sw;
    wire [23:0] rgb;
    logic [23:0] want;
    int wrong;
    string names[4] = '{"checkerboard", "stripes", "disc", "gradient"};

    pattern dut (.x(x), .y(y), .sw(sw), .rgb(rgb));

    function automatic logic [23:0] model(input int px, input int py, input int s);
        case (s)
            0: return ((px / 32) % 2 == (py / 32) % 2) ? 24'hFFFFFF : 24'h000000;
            1: return ((py / 8) % 2 == 0) ? 24'hFF0000 : 24'h0000FF;
            2: return ((px - 320) * (px - 320) + (py - 240) * (py - 240) < 10000) ? 24'hFFFF00 : 24'h000080;
            default: return {3{8'(py / 2)}};
        endcase
    endfunction

    initial begin
        for (int s = 0; s < 4; s++) begin
            test($sformatf("SW = %0d: the %s, all 640 x 480 pixels", s, names[s]));
            sw = 2'(s);
            wrong = 0;
            for (int py = 0; py < 480; py++)
                for (int px = 0; px < 640; px++) begin
                    x = 10'(px); y = 10'(py);
                    #1;
                    want = model(px, py, s);
                    if (rgb !== want) begin
                        if (wrong < 3)
                            fail($sformatf("SW = %0d, pixel x=%0d y=%0d should be %06h, got %06h",
                                           s, px, py, want, rgb));
                        else
                            failed();
                        wrong++;
                    end else passed();
                end
            if (wrong > 3)
                $display("FAIL SW = %0d: %0d of 307200 pixels are wrong in all", s, wrong);
        end
        done();
    end
endmodule
