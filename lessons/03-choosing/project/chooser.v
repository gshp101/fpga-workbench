`default_nettype none

// Lesson 3: choosing with case.
//
// The two switches make a number from 0 to 3 (SW1 is the high bit).
//   LEDs: only the LED with that number is lit (0 -> LD0, ..., 3 -> LD3),
//         but while BTN0 is held, all four are lit ("lamp test").
//   LD4:  0 -> red, 1 -> green, 2 -> blue, 3 -> white (all three colours)
//   LD5:  off
module chooser (
    input  wire [1:0] sw,
    input  wire [3:0] btn,
    output reg  [3:0] led,     // `reg` because an always block sets it
    output wire [5:0] rgb      // {LD5 blue, green, red, LD4 blue, green, red}
);
    reg [2:0] color;           // LD4 as {blue, green, red}

    always @(*) begin
        led = 4'b0000;         // a default for every path: no latches
        // TODO: light the LED chosen by sw, then handle BTN0
    end

    always @(*) begin
        color = 3'b000;
        // TODO: pick the colour with a case statement
    end

    assign rgb = {3'b000, color};
endmodule
