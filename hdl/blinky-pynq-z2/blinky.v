`default_nettype none   // catch typos: undeclared wires are an error

// PYNQ-Z2 blink: the 4 green LEDs (LD0-LD3) count up in binary.
// clk is the board's 125 MHz oscillator on pin H16.
module blinky (
    input  wire       clk,
    output wire [3:0] led
);
    // 28-bit counter, +1 every clock tick (every 8 ns).
    // Bit 24 flips every 2^24 ticks = ~0.13 s, so LD0 blinks ~3.7 times/sec,
    // LD1 at half that, and so on.
    reg [27:0] count = 0;

    always @(posedge clk)
        count <= count + 1;

    assign led = count[27:24];
endmodule
