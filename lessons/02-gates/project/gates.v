`default_nettype none

// Lesson 2: logic gates.
//
//   LD0 = BTN0 AND BTN1
//   LD1 = BTN0 OR  BTN1
//   LD2 = BTN0 XOR BTN1          (exactly one of the two pressed)
//   LD3 = all four buttons pressed
//   and while SW0 is on, all four LEDs are inverted.
//   (SW1 isn't used.)
module gates (
    input  wire [1:0] sw,
    input  wire [3:0] btn,
    output wire [3:0] led
);
    // TODO
    assign led = 4'b0000;
endmodule
