`default_nettype none
`timescale 1ps/1ps

// =============================================================================
// Simulation test: a pretend Raspberry Pi on HDMI IN, a pretend monitor on
// HDMI OUT, and the whole design in between, down to the pins.
// =============================================================================
//
//   make sim        (needs Verilator; takes a few minutes)
//
// 1. DDC: reads the EDID over I2C like the Pi does, checks all 128 bytes add up
//    to 0 and the preferred mode is 640 wide, and that address 3A gets no answer.
// 2. Sends real 640x480 frames of a pattern in which every pixel is different
//    from its neighbours, with each colour pair skewed by its own amount (up to
//    more than a pixel) and jittering edges.
// 3. Decodes what comes out like a monitor does and compares every pixel, and
//    the position of the sync pulses.
// 4. Presses BTN0: the picture must come out inverted.
// 5. Unplugs the Pi for a moment and plugs it back in with different skews:
//    the picture must come back by itself.
// =============================================================================
module tb;
    integer errors = 0;
    task automatic check(input bit ok, input string what);
        $display("%s  %s", ok ? "ok  " : "FAIL", what);
        if (!ok) errors++;
    endtask

    // ---- the board --------------------------------------------------------------
    reg clk = 0;
    always #4000 clk = ~clk;                      // 125 MHz

    reg        in_clk = 0;
    wire [2:0] in_data;
    wire       hpd, out_clk;
    wire [2:0] out_data;
    reg        btn0 = 0;
    wire [3:0] led;

    // I2C: the Pi pulls low with `pi_low`, the FPGA through the design's IOBUF.
    // (Verilator doesn't resolve pull-ups on a shared wire well, so look at the
    // design's "pull low" signal and build the wire here.)
    reg  scl = 1, pi_low = 0;
    wire sda = !(pi_low || dut.edid.pull_low);
    wire sda_pin;
    assign sda_pin = sda;

    hdmi_passthrough dut (
        .clk(clk),
        .hdmi_in_clk_p(in_clk), .hdmi_in_clk_n(~in_clk),
        .hdmi_in_data_p(in_data), .hdmi_in_data_n(~in_data),
        .hdmi_in_hpd(hpd), .hdmi_in_scl(scl), .hdmi_in_sda(sda_pin),
        .hdmi_out_clk_p(out_clk), .hdmi_out_clk_n(),
        .hdmi_out_data_p(out_data), .hdmi_out_data_n(),
        .btn0(btn0), .led(led));

    // ---- the Pi: picture ----------------------------------------------------------
    // 40 ns per pixel, 4 ns per bit. (The PLL model needs the exact period in
    // CLKIN1_PERIOD, so we send at 25.000 MHz and not 25.175.)
    localparam integer BIT = 4000;
    reg  plugged = 1;
    reg  pi_pixel = 0;                            // the Pi's internal pixel clock
    wire [9:0] x, y;
    wire de, hs, vs;
    video_timing timing (.clk(pi_pixel), .reset(1'b0), .x(x), .y(y), .de(de), .hsync(hs), .vsync(vs));

    function automatic [23:0] picture(input [9:0] px, input [9:0] py);
        picture = {px[7:0] ^ py[7:0], px[7:0] + (py[7:0] << 2) + 8'd85, {px[9:8], 6'd0} ^ (px[7:0] * 8'd37) ^ py[7:0]};
    endfunction

    wire [23:0] rgb = picture(x, y);
    wire [9:0]  sym [0:2];
    tmds_encoder pi_blue  (.clk(pi_pixel), .reset(1'b0), .data(rgb[7:0]),   .de(de), .ctrl({vs, hs}), .tmds(sym[0]));
    tmds_encoder pi_green (.clk(pi_pixel), .reset(1'b0), .data(rgb[15:8]),  .de(de), .ctrl(2'b00),    .tmds(sym[1]));
    tmds_encoder pi_red   (.clk(pi_pixel), .reset(1'b0), .data(rgb[23:16]), .de(de), .ctrl(2'b00),    .tmds(sym[2]));

    integer skew [0:2] = '{0, 1300, 46500};       // ps later than the clock pair
    integer jitter = 300;                         // each edge moves by up to this much
    reg [9:0] sending [0:2];
    reg [2:0] line = 0;
    integer k, c;
    initial forever begin
        for (k = 0; k < 10; k++) begin
            in_clk = plugged && (k < 5);
            if (k == 0) for (c = 0; c < 3; c++) sending[c] = sym[c];
            if (k == 2) pi_pixel = 1;
            if (k == 7) pi_pixel = 0;
            for (c = 0; c < 3; c++)
                line[c] <= #(skew[c] + $urandom_range(jitter)) (plugged & sending[c][k]);
            #(BIT);
        end
    end
    assign in_data = line;

    // ---- the monitor ----------------------------------------------------------------
    // The clock pair rises at the start of each symbol; sample mid-bit.
    function automatic [7:0] decode(input [9:0] s);
        reg [7:0] q; q = s[9] ? ~s[7:0] : s[7:0];
        decode = s[8] ? {q[7:1] ^ q[6:0], q[0]} : {~(q[7:1] ^ q[6:0]), q[0]};
    endfunction
    function automatic bit control(input [9:0] s);
        control = s == 10'h354 || s == 10'h0AB || s == 10'h154 || s == 10'h2AB;
    endfunction

    reg [9:0] got [0:2];
    integer   mx = 0, my = 0;                     // where the monitor thinks it is
    integer   hs_at = 0, blank = 0;
    reg       m_hs = 1, m_vs = 1, in_line = 0;
    integer   frames = 0, pixels = 0, bad = 0, bad_shape = 0;
    integer   last_pixels = 0, last_bad = 0, last_lines = 0, last_shape = 0;
    integer   j, m;
    reg [23:0] seen, want;

    always @(posedge out_clk) begin : monitor
        #(BIT / 2);
        for (j = 0; j < 10; j++) begin
            for (m = 0; m < 3; m++) got[m][j] = out_data[m];
            if (j < 9) #(BIT);
        end
        if (control(got[0])) begin
            if (in_line) begin
                if (mx != 640) bad_shape++;
                my++; in_line = 0; blank = 0;
            end
            // hsync must fall 16 pixels after the picture and last 96
            if (got[0][9] === 1'b1 || 1) begin : sync
                reg nh, nv;
                nh = (got[0] == 10'h0AB) || (got[0] == 10'h2AB);
                nv = (got[0] == 10'h154) || (got[0] == 10'h2AB);
                if (!nh && m_hs) begin hs_at = blank; if (my > 0 && my < 480 && blank != 16) bad_shape++; end
                if (nh && !m_hs && my > 0 && my < 480 && blank - hs_at != 96) bad_shape++;
                if (!nv && m_vs) begin                       // vsync: end of the frame
                    last_pixels = pixels; last_bad = bad; last_lines = my; last_shape = bad_shape;
                    pixels = 0; bad = 0; my = 0; bad_shape = 0; frames++;
                end
                m_hs = nh; m_vs = nv;
            end
            if (!control(got[1]) || !control(got[2])) bad_shape++;
            blank++;
        end else begin
            if (!in_line) begin
                if (my > 0 && blank != 160) bad_shape++;
                mx = 0; in_line = 1;
            end
            seen = {decode(got[2]), decode(got[1]), decode(got[0])};
            want = picture(mx, my);
            if (btn0) want = ~want;
            if (seen !== want) bad++;
            pixels++; mx++;
        end
    end

    task automatic check_frames(input string what);
        // the frame being shown may be a partial one: let two ends go by
        integer n; n = frames;
        wait (frames == n + 2);
        $display("      frame: %0d lines, %0d pixels, %0d wrong, %0d shape errors",
                 last_lines, last_pixels, last_bad, last_shape);
        check(last_lines == 480 && last_pixels == 640 * 480 && last_bad == 0 && last_shape == 0, what);
    endtask

    task automatic show_choice;
        $display("      delay/offset/extra: blue %0d/%0d/%0d  green %0d/%0d/%0d  red %0d/%0d/%0d",
            dut.channel[0].receiver.delay, dut.channel[0].receiver.offset, dut.align.channel[0].extra,
            dut.channel[1].receiver.delay, dut.channel[1].receiver.offset, dut.align.channel[1].extra,
            dut.channel[2].receiver.delay, dut.channel[2].receiver.offset, dut.align.channel[2].extra);
    endtask

    // ---- the Pi: DDC -------------------------------------------------------------------
    localparam integer Q = 2_500_000;             // a quarter of a 100 kHz clock
    task automatic i2c_start; pi_low = 0; #Q scl = 1; #Q pi_low = 1; #Q scl = 0; #Q; endtask
    task automatic i2c_stop;  pi_low = 1; #Q scl = 1; #Q pi_low = 0; #Q; endtask
    task automatic i2c_bit(input bit out, output bit in);
        pi_low = !out; #Q scl = 1; #Q in = sda; #Q scl = 0; #Q;
    endtask
    task automatic i2c_write(input [7:0] v, output bit acked);
        bit b;
        for (int i = 7; i >= 0; i--) i2c_bit(v[i], b);
        i2c_bit(1'b1, b);
        acked = !b;
    endtask
    task automatic i2c_read(input bit last, output [7:0] v);
        bit b;
        for (int i = 7; i >= 0; i--) begin i2c_bit(1'b1, b); v[i] = b; end
        i2c_bit(last, b);
    endtask

    reg [7:0] edid [0:127];
    reg [7:0] sum;
    bit a1, a2, a3;
    integer start_us;
    realtime t0;

    initial begin
        #20_000_000;
        // 1. EDID
        i2c_start(); i2c_write(8'h74, a1); i2c_stop();
        check(!a1, "address 3A (HDCP) is not answered");
        check(led[0] == 0, "LD0 is off before the EDID is read");
        i2c_start(); i2c_write(8'hA0, a1); i2c_write(8'h00, a2);
        i2c_start(); i2c_write(8'hA1, a3);
        check(a1 && a2 && a3, "address 50 is acknowledged");
        sum = 0;
        for (int i = 0; i < 128; i++) begin
            i2c_read(i == 127, edid[i]);
            sum += edid[i];
        end
        i2c_stop();
        check(sum == 0 && edid[0] == 0 && edid[1] == 8'hFF && edid[7] == 0, "EDID header and checksum");
        check({edid[58][7:4], edid[56]} == 640 && {edid[61][7:4], edid[59]} == 480, "EDID asks for 640x480");
        check(led[0] == 1, "LD0 is on after the EDID was read");

        // 2, 3. picture
        wait (led[2]);
        $display("      aligned %0.1f ms after power-up", $realtime / 1.0e9);
        show_choice();
        check_frames("the picture passes through unchanged");

        // 4. button
        btn0 = 1;
        check_frames("BTN0 inverts the picture");
        btn0 = 0;

        // 5. unplug and replug, now with the bit edge in the middle of the delay range
        plugged = 0;
        #30_000_000_000;
        skew = '{2900, 41700, 800};
        plugged = 1;
        t0 = $realtime;
        wait (!led[2]);
        wait (led[2]);
        $display("      aligned again %0.1f ms after plugging back in", ($realtime - t0) / 1.0e9);
        show_choice();
        check_frames("the picture comes back after replugging");

        if (errors == 0) $display("PASS"); else $display("FAILED: %0d errors", errors);
        $finish;
    end
    initial begin #1_500_000_000_000; $display("FAILED: timed out, led=%b", led); $finish; end
endmodule
