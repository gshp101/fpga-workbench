`default_nettype none

// =============================================================================
// tmds_receiver: one HDMI colour pair -> a stream of aligned 10-bit symbols
// =============================================================================
//
// Two things are unknown when bits start arriving:
//
//   A. WHEN to sample. A bit lasts 4 ns. Near its edges the voltage is still
//      moving, so we want to sample in the middle, but cable, chip and PLL
//      delays shift the bits by an unknown amount compared to our clock.
//
//   B. WHERE symbols start. The bits come in an endless row with no gaps:
//      ...0110100110110101... Any of 10 positions could be the first bit.
//
// Both have the same answer: try everything, and keep what gives sensible
// symbols. "Sensible" is easy to check, because in the blanking at the end of
// every line the Pi sends 160 control symbols in a row, and only 4 of the
// 1024 possible 10-bit patterns are control symbols. Picture data can't
// imitate a run of 128.
//
// The path of a bit
//   pin -> IDELAYE2 (adjustable delay, 0-31 steps of 78 ps) -> IDDR (samples on
//   both clock edges, 2 bits per clk_bit tick) -> 10-bit shift register ->
//   clk_pixel domain -> pick 10 bits starting at `offset`
//
// Moving the delay slides the bits past our sampling moment, which solves A;
// `offset` solves B.
//
// The search
//   For every delay 0..31: is there an offset at which we see 128 control
//   symbols in a row? The delays that work form a window (the "eye"). We pick
//   the middle of the widest window, as far from both edges as possible:
//
//     delay:   0         8         16        24     31
//     works?   ..XXXXXXX...XXXXXXXXXXXXXXXXXXXXXXXXXX
//                                      ^ use this one
//
//   31 steps cover 2.4 ns of the 4 ns bit, so the window can be cut off at
//   either end of the range. That still leaves plenty: at worst the bit edge
//   is in the middle of the range, with about 1 ns of good delays on each side.
//
// The whole search takes a few hundredths of a second. Afterwards we keep watching: with no run of
// control symbols for 20 ms (that's a whole frame), the search starts again.
// =============================================================================
module tmds_receiver (
    input  wire       clk_pixel,
    input  wire       clk_bit,      // 5 x clk_pixel, in step with it
    input  wire       reset,        // synchronous to clk_pixel
    input  wire       in_p,         // the HDMI pair
    input  wire       in_n,
    output reg  [9:0] symbol,       // one TMDS symbol per clk_pixel, first bit in [0]
    output wire       aligned       // 1 = symbol is trustworthy
);
    // ---- pin, adjustable delay, double-rate sampling ----------------------------
    reg  [4:0] delay = 0;           // 0..31, in steps of 78 ps
    reg        delay_load = 0;      // pulse: make the delay line use `delay`

    wire from_pin, delayed, first, second;
    IBUFDS pin (.I(in_p), .IB(in_n), .O(from_pin));

    IDELAYE2 #(
        .IDELAY_TYPE   ("VAR_LOAD"),   // the delay is set from logic, at run time
        .DELAY_SRC     ("IDATAIN"),    // delay the signal from the pin
        .IDELAY_VALUE  (0),
        .REFCLK_FREQUENCY(200.0),
        .HIGH_PERFORMANCE_MODE("TRUE"),
        .SIGNAL_PATTERN("DATA"),
        .CINVCTRL_SEL  ("FALSE"),
        .PIPE_SEL      ("FALSE")
    ) delay_line (
        .IDATAIN(from_pin), .DATAOUT(delayed),
        .C(clk_pixel), .LD(delay_load), .CNTVALUEIN(delay),
        .CE(1'b0), .INC(1'b0), .REGRST(1'b0), .LDPIPEEN(1'b0),
        .CINVCTRL(1'b0), .DATAIN(1'b0), .CNTVALUEOUT()
    );

    // SAME_EDGE_PIPELINED: the bit sampled on the rising edge (`first`) and the
    // one on the falling edge after it (`second`) come out together.
    IDDR #(
        .DDR_CLK_EDGE("SAME_EDGE_PIPELINED"), .INIT_Q1(1'b0), .INIT_Q2(1'b0), .SRTYPE("SYNC")
    ) sampler (
        .C(clk_bit), .CE(1'b1), .D(delayed), .R(1'b0), .S(1'b0), .Q1(first), .Q2(second));

    // Collect 10 bits. The newest enter at the top, so bit 0 is the oldest.
    // This is all the logic that runs on the fast clock.
    reg [9:0] shift;
    always @(posedge clk_bit) shift <= {second, first, shift[9:2]};

    // ---- into the pixel clock domain, and pick the symbol boundary -------------------
    // Every clk_pixel edge is also a clk_bit edge (same PLL), so reading
    // `shift` here is an ordinary flip-flop to flip-flop path. Of two
    // consecutive words, 20 bits, a symbol starts at one of positions 0..9.
    reg  [9:0]  word, word_before;
    reg  [3:0]  offset = 0;
    wire [19:0] both = {word, word_before};
    always @(posedge clk_pixel) begin
        word        <= shift;
        word_before <= word;
        symbol      <= both[offset +: 10];
    end

    // ---- count control symbols in a row ----------------------------------------------
    localparam ENOUGH = 128;
    wire is_control = (symbol == 10'b1101010100) || (symbol == 10'b0010101011) ||
                      (symbol == 10'b0101010100) || (symbol == 10'b1010101011);
    reg  [7:0] in_a_row = 0;
    wire       found = (in_a_row == ENOUGH);
    reg        restart_count = 0;
    always @(posedge clk_pixel)
        if (!is_control || restart_count || found) in_a_row <= 0;
        else                                       in_a_row <= in_a_row + 1'b1;

    // ---- the search ------------------------------------------------------------------
    localparam SET    = 3'd0,   // load the delay line
               SETTLE = 3'd1,   // let old bits drain out of the pipeline
               LISTEN = 3'd2,   // is there a run of control symbols?
               NEXT   = 3'd3,   // note the result, on to the next delay
               CHOOSE = 3'd4,   // all 32 tried: take the middle of the best window
               GOOD   = 3'd5;   // done; keep watching
    reg [2:0]  state = SET;
    reg [18:0] timer = 0;
    reg [3:0]  tries = 0;        // offsets tried at this delay
    reg        works = 0;        // this delay works (at `offset`)
    reg        final_choice = 0; // the delay being loaded is the chosen one

    reg [5:0]  window = 0;       // length of the window we are in
    reg [3:0]  window_offset = 0;
    reg [5:0]  best = 0;         // the longest so far...
    reg [4:0]  best_end = 0;     // ...its last delay...
    reg [3:0]  best_offset = 0;  // ...and its offset

    wire [3:0] next_offset = (offset == 9) ? 4'd0 : offset + 1'b1;
    // The current window including this delay. If the offset changed, we have
    // crossed from one bit into the next: that's a new window.
    wire [5:0] window_now = !works ? 6'd0 :
                            (window != 0 && offset == window_offset) ? window + 1'b1 : 6'd1;

    assign aligned = (state == GOOD);

    always @(posedge clk_pixel) begin
        delay_load    <= 0;
        restart_count <= 0;
        timer         <= timer + 1'b1;
        if (reset) begin
            state <= SET; delay <= 0; tries <= 0; final_choice <= 0;
            window <= 0; best <= 0; timer <= 0;
        end else case (state)
            SET: begin
                delay_load <= 1;
                timer      <= 0;
                state      <= SETTLE;
            end
            SETTLE: begin
                restart_count <= 1;
                if (timer[4]) begin
                    timer <= 0;
                    state <= final_choice ? GOOD : LISTEN;
                end
            end
            LISTEN:
                // 2048 pixels is more than two lines, so at the right offset
                // we are sure to hear a complete horizontal blanking.
                if (found) begin
                    works <= 1;
                    state <= NEXT;
                end else if (timer[11]) begin
                    if (tries == 9) begin        // no offset works at this delay
                        works <= 0;
                        state <= NEXT;
                    end else begin
                        tries  <= tries + 1'b1;
                        offset <= next_offset;
                        timer  <= 0;
                        state  <= SETTLE;
                    end
                end
            NEXT: begin
                window        <= window_now;
                window_offset <= offset;
                if (window_now > best) begin
                    best        <= window_now;
                    best_end    <= delay;
                    best_offset <= offset;
                end
                tries <= 0;
                delay <= delay + 1'b1;           // wraps to 0 after 31
                state <= (delay == 31) ? CHOOSE : SET;
            end
            CHOOSE: begin
                window <= 0;
                best   <= 0;
                if (best >= 4) begin             // at least 0.3 ns wide
                    delay        <= best_end - best[5:1];
                    offset       <= best_offset;
                    final_choice <= 1;
                end
                state <= SET;                    // else: search again from delay 0
            end
            GOOD:
                if (found) timer <= 0;
                else if (&timer) begin           // 2^19 pixels = 20 ms with no run
                    delay        <= 0;
                    final_choice <= 0;
                    state        <= SET;
                end
            default: state <= SET;
        endcase
    end
endmodule
