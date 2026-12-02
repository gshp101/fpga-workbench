`default_nettype none   // a typo'd signal name is an error, not a new wire

// Lesson 1: switches and buttons straight to LEDs.
//
// Make the LEDs follow the inputs:
//   LD0 = SW0     LD1 = SW1     LD2 = BTN2     LD3 = BTN3
// (BTN0 and BTN1 aren't used in this lesson.)
module wires (
    input  wire [1:0] sw,    // slide switches, 1 = on
    input  wire [3:0] btn,   // push buttons, 1 = pressed
    output wire [3:0] led    // green LEDs, 1 = lit
);
    // TODO: replace this line. Right now every LED is tied to 0 (off).
    assign led = 4'b0000;
endmodule
