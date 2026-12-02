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

    // A "2-to-4 decoder" followed by a 2-way multiplexer.
    always @(*) begin
        led = 4'b0000;
        case (sw)
            2'd0: led = 4'b0001;
            2'd1: led = 4'b0010;
            2'd2: led = 4'b0100;
            2'd3: led = 4'b1000;
        endcase
        if (btn[0])
            led = 4'b1111;     // a later assignment overrides an earlier one
    end
    // The decoder could also be written  4'b0001 << sw  and the whole
    // block as  assign led = btn[0] ? 4'b1111 : (4'b0001 << sw);

    // A 4-way multiplexer choosing between constants.
    always @(*) begin
        color = 3'b000;
        case (sw)
            2'd0: color = 3'b001;   // red
            2'd1: color = 3'b010;   // green
            2'd2: color = 3'b100;   // blue
            2'd3: color = 3'b111;   // white
        endcase
    end

    assign rgb = {3'b000, color};
endmodule
