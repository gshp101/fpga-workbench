`default_nettype none

// Lesson 6: lesson 5's press counter, with your debouncer in front of each
// button. You don't need to change this file; write debounce.v.
//
//   BTN0 adds 1, BTN1 subtracts 1, BTN3 held = 0.
module debounced_counter #(
    parameter DEBOUNCE_CYCLES = 1_250_000   // 10 ms at 125 MHz
) (
    input  wire       clk,
    input  wire [3:0] btn,
    output wire [3:0] led
);
    // Four copies of your module, one per button. `generate for` stamps out
    // hardware in a loop: this makes 4 separate debouncers, not one that
    // runs 4 times.
    wire [3:0] btn_clean;
    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : debouncers
            debounce #(.STABLE_CYCLES(DEBOUNCE_CYCLES)) db (
                .clk(clk), .in(btn[i]), .out(btn_clean[i]));
        end
    endgenerate

    // Edge detector and counter from lesson 5. No synchronizer needed here:
    // the debouncer already has one.
    reg  [3:0] btn_last = 0;
    always @(posedge clk)
        btn_last <= btn_clean;
    wire [3:0] pressed = btn_clean & ~btn_last;

    reg [3:0] count = 0;
    always @(posedge clk) begin
        if (btn_clean[3])
            count <= 4'd0;
        else if (pressed[0])
            count <= count + 1'b1;
        else if (pressed[1])
            count <= count - 1'b1;
    end

    assign led = count;
endmodule
