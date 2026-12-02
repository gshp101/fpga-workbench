`default_nettype none

// Lesson 8: LEDs at different brightnesses. You write pwm.v; this file uses
// it 10 times.
//
//   LD0-LD3  a staircase: very dim, dim, medium, full
//   LD4      "breathes": fades up and down about every 4 seconds,
//            in the colour chosen by SW1..SW0 (red, green, blue, white)
//   LD5      a mixed colour: hold BTN0/BTN1/BTN2 to add red/green/blue
module dimmer (
    input  wire       clk,
    input  wire [1:0] sw,
    input  wire [3:0] btn,
    output wire [3:0] led,
    output wire [5:0] rgb       // {LD5 b,g,r, LD4 b,g,r}
);
    // LD0-LD3: four PWMs with fixed duties. The eye's response to light is
    // roughly logarithmic, so the steps grow by 4x to look even.
    pwm p0 (.clk(clk), .duty(8'd4),   .out(led[0]));
    pwm p1 (.clk(clk), .duty(8'd16),  .out(led[1]));
    pwm p2 (.clk(clk), .duty(8'd64),  .out(led[2]));
    pwm p3 (.clk(clk), .duty(8'd255), .out(led[3]));

    // LD4: a triangle wave for the duty. `level` goes up 0..255, then down
    // 255..0, taking one step every 2^20 clock cycles (8.4 ms). 512 steps
    // make one breath of about 4.3 s on the board (about 40 s in the
    // simulator, which runs slower than the chip).
    reg [19:0] prescale = 0;
    reg [7:0]  level = 0;
    reg        going_up = 1;
    always @(posedge clk) begin
        prescale <= prescale + 1'b1;
        if (prescale == 0) begin
            if (going_up) begin
                if (level == 8'd255) going_up <= 0; else level <= level + 1'b1;
            end else begin
                if (level == 8'd0)   going_up <= 1; else level <= level - 1'b1;
            end
        end
    end
    // Squaring the level makes the fade look smooth to the eye (see above):
    // the top 8 bits of level * level.
    wire [15:0] squared = level * level;
    wire breathe;
    pwm p4 (.clk(clk), .duty(squared[15:8]), .out(breathe));
    wire [2:0] color = (sw == 2'd0) ? 3'b001 : (sw == 2'd1) ? 3'b010 :
                       (sw == 2'd2) ? 3'b100 : 3'b111;
    assign rgb[2:0] = color & {3{breathe}};

    // LD5: each button adds one colour at a quarter brightness.
    pwm p5r (.clk(clk), .duty(btn[0] ? 8'd64 : 8'd0), .out(rgb[3]));
    pwm p5g (.clk(clk), .duty(btn[1] ? 8'd64 : 8'd0), .out(rgb[4]));
    pwm p5b (.clk(clk), .duty(btn[2] ? 8'd64 : 8'd0), .out(rgb[5]));
endmodule
