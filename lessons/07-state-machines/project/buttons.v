`default_nettype none

// The four buttons, cleaned up: a debouncer (debounce.v, from lesson 6) on
// each, then an edge detector (lesson 5). press[i] is 1 for exactly one
// clock cycle each time button i goes down.
module buttons #(
    parameter DEBOUNCE_CYCLES = 1_250_000   // 10 ms at 125 MHz
) (
    input  wire       clk,
    input  wire [3:0] btn,        // straight from the pins
    output wire [3:0] held,       // debounced: 1 while pressed
    output wire [3:0] press       // one-cycle pulse per press
);
    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : debouncers
            debounce #(.STABLE_CYCLES(DEBOUNCE_CYCLES)) db (
                .clk(clk), .in(btn[i]), .out(held[i]));
        end
    endgenerate

    reg [3:0] last = 0;
    always @(posedge clk)
        last <= held;
    assign press = held & ~last;
endmodule
