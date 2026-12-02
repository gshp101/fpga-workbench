`default_nettype none

// Lesson 2: logic gates.
//
//   LD0 = BTN0 AND BTN1
//   LD1 = BTN0 OR  BTN1
//   LD2 = BTN0 XOR BTN1          (exactly one of the two pressed)
//   LD3 = all four buttons pressed
//   and while SW0 is on, all four LEDs are inverted.
module gates (
    input  wire [1:0] sw,
    input  wire [3:0] btn,
    output wire [3:0] led
);
    // A wire declared inside a module is an internal net: a name for a
    // signal that isn't a port. It's like a local variable, except that it
    // is a real wire in the circuit.
    wire [3:0] result = {
        &btn,               // bit 3: reduction AND, all four bits ANDed together
        btn[0] ^ btn[1],    // bit 2
        btn[0] | btn[1],    // bit 1
        btn[0] & btn[1]     // bit 0
    };

    // {4{sw[0]}} is sw[0] repeated 4 times: 0000 or 1111. XOR with 1111
    // inverts every bit, XOR with 0000 changes nothing. (An alternative:
    // assign led = sw[0] ? ~result : result;  which you'll meet in lesson 3.)
    assign led = result ^ {4{sw[0]}};
endmodule
