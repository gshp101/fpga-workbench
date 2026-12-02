`default_nettype none   // a typo'd signal name is an error, not a new wire

// Lesson 1: switches and buttons straight to LEDs.
//
// Make the LEDs follow the inputs:
//   LD0 = SW0     LD1 = SW1     LD2 = BTN2     LD3 = BTN3
module wires (
    input  wire [1:0] sw,    // slide switches, 1 = on
    input  wire [3:0] btn,   // push buttons, 1 = pressed
    output wire [3:0] led    // green LEDs, 1 = lit
);
    // One wire per LED. After synthesis there is no logic here at all: the
    // tools route each input pin to an output pin through the chip.
    assign led[0] = sw[0];
    assign led[1] = sw[1];
    assign led[2] = btn[2];
    assign led[3] = btn[3];

    // The same in one line, with a concatenation (highest bits first):
    //   assign led = {btn[3:2], sw};
endmodule
