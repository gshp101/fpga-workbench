`default_nettype none

// =============================================================================
// tmds_encoder: 8 bits of colour -> one 10-bit TMDS symbol
// =============================================================================
//
// TMDS = "Transition-Minimized Differential Signalling", the line code used
// by DVI and HDMI. Why not just send the 8 colour bits?
//
//   * Fewer transitions. Every 0->1 or 1->0 change on a 250 Mbit/s wire
//     radiates noise and smears with its neighbours. Stage 1 below re-codes
//     the byte so it has at most ~4 transitions instead of up to 7.
//
//   * DC balance. The link is AC-coupled in places, and a long run of more
//     1s than 0s would drift the average voltage. Stage 2 keeps a running
//     count of (ones - zeros) sent so far and, when it is getting lopsided,
//     sends the next symbol inverted to pull it back toward zero.
//
//   * Synchronisation. During blanking we send four special control symbols
//     instead. They have many transitions (e.g. 1101010100), which no data
//     symbol has, so the receiver can find where each 10-bit symbol starts.
//
// The 10 output bits are:
//   tmds[7:0]  the re-coded byte (inverted if tmds[9] is 1)
//   tmds[8]    1 = stage 1 used XOR, 0 = it used XNOR
//   tmds[9]    1 = tmds[7:0] was inverted for DC balance
// Bit 0 is sent first on the wire.
//
// This follows the flow chart in the DVI 1.0 spec, section 3.3.
// =============================================================================
module tmds_encoder (
    input  wire       clk,      // pixel clock
    input  wire       reset,
    input  wire [7:0] data,     // colour value, used when de = 1
    input  wire       de,       // 1 = send data, 0 = send a control symbol
    input  wire [1:0] ctrl,     // control bits (blue channel: {vsync, hsync})
    output reg  [9:0] tmds
);
    // Count the 1s in a byte. (A function is evaluated at compile time into
    // plain adder logic; it does not "run" like software.)
    function [3:0] ones8(input [7:0] v);
        ones8 = v[0] + v[1] + v[2] + v[3] + v[4] + v[5] + v[6] + v[7];
    endfunction

    // ---- Stage 1: minimise transitions -------------------------------------
    // Each bit q_m[i] is formed from data[i] and the previous q_m bit, using
    // either XOR or XNOR. XOR/XNOR of neighbours means "flip only when the
    // input says so", which turns runs of alternating bits into runs of
    // equal bits. Which of the two gives fewer transitions depends on how
    // many 1s the byte has; the spec's rule is below.
    wire [3:0] n1_data  = ones8(data);
    wire       use_xnor = (n1_data > 4) || (n1_data == 4 && data[0] == 1'b0);

    wire [8:0] q_m;
    assign q_m[0] = data[0];
    genvar i;
    generate
        for (i = 1; i < 8; i = i + 1) begin : stage1
            assign q_m[i] = use_xnor ? ~(q_m[i-1] ^ data[i]) : (q_m[i-1] ^ data[i]);
        end
    endgenerate
    assign q_m[8] = ~use_xnor;        // tell the receiver which one we used

    // ---- Stage 2: DC balance -----------------------------------------------
    // disparity = (number of 1s) - (number of 0s) in q_m[7:0], from -8 to +8.
    // cnt is the running total of disparity actually sent; we keep it near 0.
    wire [3:0]        n1_qm     = ones8(q_m[7:0]);
    wire signed [4:0] disparity = $signed({1'b0, n1_qm, 1'b0}) - 5'sd8; // 2*n1 - 8
    reg  signed [4:0] cnt;

    always @(posedge clk) begin
        if (reset) begin
            tmds <= 10'b1101010100;           // any control symbol will do
            cnt  <= 0;
        end else if (!de) begin
            // Blanking: send a control symbol and forget the running count.
            case (ctrl)
                2'b00: tmds <= 10'b1101010100;
                2'b01: tmds <= 10'b0010101011;
                2'b10: tmds <= 10'b0101010100;
                2'b11: tmds <= 10'b1010101011;
            endcase
            cnt <= 0;
        end else if (cnt == 0 || disparity == 0) begin
            // Balanced so far, or this symbol is balanced: no inversion
            // needed. Use q_m[8] to choose, so the long-run average stays even.
            tmds[9]   <= ~q_m[8];
            tmds[8]   <=  q_m[8];
            tmds[7:0] <=  q_m[8] ? q_m[7:0] : ~q_m[7:0];
            cnt <= q_m[8] ? cnt + disparity : cnt - disparity;
        end else if ((cnt > 0 && disparity > 0) || (cnt < 0 && disparity < 0)) begin
            // Sending q_m as-is would make the imbalance worse: invert it.
            tmds[9]   <= 1'b1;
            tmds[8]   <= q_m[8];
            tmds[7:0] <= ~q_m[7:0];
            cnt <= cnt + $signed({3'b000, q_m[8], 1'b0}) - disparity;   // + 2*q_m[8]
        end else begin
            // q_m already pulls the count back toward 0: send it as-is.
            tmds[9]   <= 1'b0;
            tmds[8]   <= q_m[8];
            tmds[7:0] <= q_m[7:0];
            cnt <= cnt - $signed({3'b000, ~q_m[8], 1'b0}) + disparity;  // - 2*(~q_m[8])
        end
    end
endmodule
