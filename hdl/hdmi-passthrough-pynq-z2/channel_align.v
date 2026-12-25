`default_nettype none

// =============================================================================
// channel_align: line the red, green and blue streams up with each other
// =============================================================================
//
// Each receiver found its own symbol boundaries, but not at the same moment,
// and the three wire pairs aren't exactly equally long. So one colour can be a
// pixel or two behind another, which would show as coloured fringes.
//
// The visible part of a line starts on all three channels at the same pixel.
// So we time those starts: the channel that starts last gets no extra delay,
// and the others are delayed until they match it.
//
//     blue   ____|#########        started 1 tick before the last: delay 1
//     green  _____|########        last: delay 0
//     red    ___|##########        delay 2
//
// A start only counts after at least 8 blanking symbols, and only if all three
// channels start within 3 ticks. A single damaged symbol can't do that, so it
// can't disturb the alignment.
// =============================================================================
module channel_align (
    input  wire        clk,
    input  wire        reset,
    input  wire [23:0] in_data,    // {red, green, blue}
    input  wire [2:0]  in_de,
    input  wire [1:0]  in_ctrl,    // blue's control bits: {vsync, hsync}
    output reg  [7:0]  red, green, blue,
    output reg         de,
    output reg         hsync, vsync
);
    wire [2:0]  start;             // this channel's line starts right now
    wire [8:0]  age;               // ticks since its last start, 3 bits each, stops at 7
    wire [23:0] data;              // after the extra delay
    wire [2:0]  data_de;

    wire [2:0] recent = {age[8:6] <= 3, age[5:3] <= 3, age[2:0] <= 3};
    wire       measure = (|start) && (&recent);     // the last one just started

    genvar i;
    generate
        for (i = 0; i < 3; i = i + 1) begin : channel
            reg [3:0] quiet = 0;                    // blanking symbols in a row, up to 8
            reg [2:0] age_before = 7;
            assign start[i] = in_de[i] && quiet[3];
            assign age[3*i +: 3] = start[i] ? 3'd0 :
                                   (age_before == 7) ? 3'd7 : age_before + 1'b1;

            // A short pipeline; `extra` picks how far back to look.
            reg [8:0] before1, before2, before3;    // {de, data} of 1, 2, 3 ticks ago
            reg [1:0] extra = 0;
            wire [8:0] now = {in_de[i], in_data[8*i +: 8]};
            wire [8:0] pick = (extra == 0) ? now     : (extra == 1) ? before1 :
                              (extra == 2) ? before2 : before3;
            assign {data_de[i], data[8*i +: 8]} = pick;

            always @(posedge clk) begin
                {before3, before2, before1} <= {before2, before1, now};
                age_before <= age[3*i +: 3];
                if (in_de[i])       quiet <= 0;
                else if (!quiet[3]) quiet <= quiet + 1'b1;
                if (reset)        extra <= 0;
                else if (measure) extra <= age[3*i +: 2];
            end
        end
    endgenerate

    // The sync bits travel on blue, so they get blue's delay too.
    reg  [1:0] ctrl1, ctrl2, ctrl3;
    wire [1:0] extra_blue = channel[0].extra;
    wire [1:0] ctrl = (extra_blue == 0) ? in_ctrl : (extra_blue == 1) ? ctrl1 :
                      (extra_blue == 2) ? ctrl2   : ctrl3;

    always @(posedge clk) begin
        {ctrl3, ctrl2, ctrl1} <= {ctrl2, ctrl1, in_ctrl};
        {red, green, blue} <= data;
        // "Visible" is a vote, two out of three, so one damaged symbol on one
        // wire can't make a hole in the line.
        de <= (data_de[0] & data_de[1]) | (data_de[1] & data_de[2]) | (data_de[0] & data_de[2]);
        if (!data_de[0]) {vsync, hsync} <= ctrl;
    end
endmodule
