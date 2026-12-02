// Checker for lesson 12: draws the sprite at a few places over a test
// background and compares every visible pixel. It reads the same
// sprite.mem as your design, so your own drawings work too.
`timescale 1ns/1ps
module tb;
    `include "check.svh"

    logic [9:0] x, y, sx, sy;
    logic [23:0] bg;
    wire  [23:0] rgb;
    logic [23:0] want;
    logic [1:0] image [0:255];
    logic [23:0] palette [0:3];
    int wrong, code;
    int places[4][2] = '{'{0, 0}, '{100, 37}, '{288, 208}, '{576, 416}};

    sprite dut (.x(x), .y(y), .sprite_x(sx), .sprite_y(sy), .background(bg), .rgb(rgb));

    initial begin
        $readmemh("sprite.mem", image);
        palette[1] = 24'h000000; palette[2] = 24'hFFD000; palette[3] = 24'hFFFFFF;
        foreach (places[p]) begin
            sx = 10'(places[p][0]);
            sy = 10'(places[p][1]);
            test($sformatf("the sprite at %0d,%0d: all 640 x 480 pixels", sx, sy));
            wrong = 0;
            for (int py = 0; py < 480; py++)
                for (int px = 0; px < 640; px++) begin
                    x = 10'(px); y = 10'(py);
                    bg = {x[7:0], y[7:0], 8'h55};     // a different colour at every pixel
                    #1;
                    want = bg;
                    if (px >= sx && px < sx + 64 && py >= sy && py < sy + 64) begin
                        code = image[((py - sy) / 4) * 16 + (px - sx) / 4];
                        if (code != 0) want = palette[code];
                    end
                    if (rgb !== want) begin
                        if (wrong < 3)
                            fail($sformatf("sprite at %0d,%0d: pixel x=%0d y=%0d should be %06h%s, got %06h",
                                           sx, sy, px, py, want, opt(want == bg, " (the background)"), rgb));
                        else
                            failed();
                        wrong++;
                    end else passed();
                end
            if (wrong > 3)
                $display("FAIL sprite at %0d,%0d: %0d of 307200 pixels are wrong in all", sx, sy, wrong);
        end
        done();
    end
endmodule
