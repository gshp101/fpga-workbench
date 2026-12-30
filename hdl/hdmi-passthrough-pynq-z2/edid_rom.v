`default_nettype none

// =============================================================================
// edid_rom: answers the Pi's question "what kind of monitor are you?"
// =============================================================================
//
// Every monitor holds a 128-byte description of itself, the EDID, which the
// source reads over DDC: two wires in the HDMI cable, SCL (clock) and SDA
// (data), that speak I2C. Ours says:
//
//   - preferred picture: 640x480 at 60 Hz (25.175 MHz pixel clock)
//   - a plain digital (DVI) monitor, with no HDMI extension block. The Pi then
//     sends pure video, no audio packets, which keeps the receiver simple.
//
// gen_edid.py makes the table below and explains every byte.
//
// I2C in one minute
//   The Pi drives SCL. Both sides can only pull SDA low; a resistor pulls it
//   high when nobody does. SDA changes while SCL is low and is read while SCL
//   is high. Two exceptions mark the ends of a conversation:
//     START  SDA falls while SCL is high
//     STOP   SDA rises while SCL is high
//   Bytes go most significant bit first, and after each one the receiving side
//   pulls SDA low for one more clock: "acknowledge", got it.
//
//   Reading the EDID looks like this:
//     START  A0 (address 50, write)  00 (start at byte 0)
//     START  A1 (address 50, read)   byte 0, byte 1, ... STOP
//   We only acknowledge address 50. In particular we stay silent at 3A, where
//   HDCP copy protection would be negotiated.
// =============================================================================
module edid_rom (
    input  wire clk,            // 125 MHz, always running
    input  wire scl,
    inout  wire sda,
    output reg  was_read = 0    // 1 once the Pi has read all 128 bytes
);
    localparam [0:1023] EDID = {
        128'h00FFFFFF_FFFFFF00_1A070100_00000000,
        128'h01240103_81000078_0EEE91A3_544C9926,
        128'h0F505420_00000101_01010101_01010101,
        128'h01010101_0101D609_80A020E0_2D101060,
        128'hA2000000_00000018_000000FC_00465047,
        128'h41205041_53535448_52550000_00FD003B,
        128'h3D1F2003_000A2020_20202020_00000010,
        128'h00000000_00000000_00000000_000000A5
    };

    // SDA is "open drain": we either pull it low or let go of it.
    reg  pull_low = 0;
    wire sda_pin;
    IOBUF sda_buffer (.IO(sda), .O(sda_pin), .I(1'b0), .T(!pull_low));   // T = 1: let go

    // Clean up both wires: sample every 8 ticks (64 ns) and believe a change
    // only when 4 samples in a row agree. I2C is slow (5 us per half clock),
    // so this costs nothing and removes ringing and noise.
    reg [2:0] divider = 0;
    reg [1:0] scl_sync = 3, sda_sync = 3;
    reg [3:0] scl_history = 15, sda_history = 15;
    reg       c = 1, d = 1;                 // the clean SCL and SDA...
    reg       c_before = 1, d_before = 1;   // ...and one tick ago
    always @(posedge clk) begin
        divider  <= divider + 1'b1;
        scl_sync <= {scl_sync[0], scl};
        sda_sync <= {sda_sync[0], sda_pin};
        if (divider == 0) begin
            scl_history <= {scl_history[2:0], scl_sync[1]};
            sda_history <= {sda_history[2:0], sda_sync[1]};
        end
        if (&scl_history) c <= 1; else if (~|scl_history) c <= 0;
        if (&sda_history) d <= 1; else if (~|sda_history) d <= 0;
        c_before <= c;
        d_before <= d;
    end
    wire start    = c && c_before && !d && d_before;
    wire stop     = c && c_before && d && !d_before;
    wire scl_rise = c && !c_before;
    wire scl_fall = !c && c_before;

    localparam IDLE    = 3'd0,   // not for us; wait for a START
               ADDRESS = 3'd1,   // receiving the address byte
               POINTER = 3'd2,   // receiving "start at byte n"
               ACK     = 3'd3,   // we acknowledge a byte
               SEND    = 3'd4,   // we send a byte
               ANSWER  = 3'd5;   // the Pi acknowledges it, or has had enough
    reg [2:0] state = IDLE, after_ack = IDLE;
    reg [3:0] bits = 0;          // bits done in this byte
    reg [7:0] shift = 0;
    reg [7:0] pointer = 0;       // next EDID byte to send
    reg       more = 0;

    // Bytes 128-255 would be an extension block. We have none: read as 0.
    wire [7:0] rom_byte = pointer[7] ? 8'h00 : EDID[{pointer[6:0], 3'b000} +: 8];

    always @(posedge clk) begin
        if (start) begin
            state <= ADDRESS; bits <= 0; pull_low <= 0;
        end else if (stop) begin
            state <= IDLE; pull_low <= 0;
        end else case (state)
            ADDRESS, POINTER: begin
                if (scl_rise) begin
                    shift <= {shift[6:0], d};
                    bits  <= bits + 1'b1;
                end
                if (scl_fall && bits == 8) begin
                    bits <= 0;
                    if (state == POINTER) begin
                        pointer   <= shift;
                        after_ack <= POINTER;    // (further written bytes just move the pointer)
                        state     <= ACK;
                        pull_low  <= 1;
                    end else if (shift[7:1] == 7'h50) begin
                        after_ack <= shift[0] ? SEND : POINTER;
                        state     <= ACK;
                        pull_low  <= 1;
                    end else
                        state     <= IDLE;
                end
            end
            ACK:
                if (scl_fall) begin              // the acknowledge clock is over
                    state    <= after_ack;
                    pull_low <= 0;
                    if (after_ack == SEND) begin // put the first bit out right away
                        shift    <= {rom_byte[6:0], 1'b0};
                        pull_low <= !rom_byte[7];
                    end
                end
            SEND:
                if (scl_fall) begin
                    if (bits == 7) begin         // all 8 bits sent: let the Pi answer
                        bits     <= 0;
                        pull_low <= 0;
                        state    <= ANSWER;
                    end else begin
                        bits     <= bits + 1'b1;
                        pull_low <= !shift[7];
                        shift    <= {shift[6:0], 1'b0};
                    end
                end
            ANSWER: begin
                if (scl_rise) begin
                    more    <= !d;               // low = "next byte please"
                    pointer <= pointer + 1'b1;
                    if (pointer == 127) was_read <= 1;
                end
                if (scl_fall) begin
                    state <= more ? SEND : IDLE;
                    if (more) begin
                        shift    <= {rom_byte[6:0], 1'b0};
                        pull_low <= !rom_byte[7];
                    end
                end
            end
            default: ;                           // IDLE
        endcase
    end
endmodule
