`default_nettype none

// =============================================================================
// tmds_decoder: one 10-bit TMDS symbol -> 8 bits of colour, or 2 control bits
// =============================================================================
//
// The exact reverse of tmds_encoder.v (its comments explain the code):
//   - the 4 control symbols mean "blanking" and carry 2 control bits; on the
//     blue channel those are hsync and vsync
//   - in any other symbol, bit 9 says the byte was inverted, and bit 8 says
//     whether neighbouring bits were combined with XOR or XNOR; undo both
// =============================================================================
module tmds_decoder (
    input  wire       clk,
    input  wire [9:0] tmds,
    output reg  [7:0] data,     // colour, when de = 1
    output reg        de,       // 1 = pixel, 0 = control symbol
    output reg  [1:0] ctrl      // control bits, when de = 0
);
    wire [7:0] q = tmds[9] ? ~tmds[7:0] : tmds[7:0];

    always @(posedge clk) begin
        data <= tmds[8] ? {q[7:1] ^ q[6:0], q[0]} : {~(q[7:1] ^ q[6:0]), q[0]};
        de   <= 0;
        case (tmds)
            10'b1101010100: ctrl <= 2'b00;
            10'b0010101011: ctrl <= 2'b01;
            10'b0101010100: ctrl <= 2'b10;
            10'b1010101011: ctrl <= 2'b11;
            default:        de   <= 1;
        endcase
    end
endmodule
