// =============================================================================
// boardsim harness: runs a Verilated design as a virtual PYNQ-Z2
// =============================================================================
//
// Verilator turns the Verilog into a C++ class (Vboardsim_top). This file is
// the main() around it. It is the same for every design: boardsim.py writes
// a small Verilog wrapper, boardsim_top, that connects the design's ports to
// fixed "board" ports, so here we only ever deal with:
//
//   inputs   bs_clk125    the board's 125 MHz oscillator
//            bs_btn[3:0]  push buttons BTN0-3      (1 = pressed)
//            bs_sw[1:0]   slide switches SW0-1     (1 = up/on)
//            bs_hdmi_hpd  HDMI OUT hot-plug detect (1 = monitor connected)
//   outputs  bs_led[3:0]  green LEDs LD0-3
//            bs_rgb[5:0]  RGB LEDs: LD4 r,g,b then LD5 r,g,b
//            bs_hdmi_clk, bs_hdmi_d[2:0]   HDMI OUT clock and data pairs (+ wire)
//            bs_has_clock 1 if the design has a port on the clock pin
//
// Time: we toggle the 125 MHz oscillator input (bs_clk125) every 4 ns. The
// PLL models make their own clocks with Verilog delays; Verilator's --timing
// mode keeps a queue of "things that happen at time t" for those, and
// nextTimeSlot() tells us when the next one is. We always jump straight to
// whichever comes first.
//
// Talking to the IDE
// ------------------
// stdin, text lines (the IDE writes them):
//     btn <0-3> <0|1>      press / release a button
//     sw <0-1> <0|1>       flip a switch
//     hpd <0|1>            plug / unplug the virtual monitor
//     pause | run          stop / continue simulated time
//     realtime <0|1>       1 = never run faster than the real board
//     trace <file.vcd>     start recording every signal to a waveform file
//     trace off            stop recording (it also stops by itself at 50 MB)
//     quit
// stdout, binary messages (little-endian): 1 byte type, 4 bytes length, data
//     'S' status: u64 time in ps, u8 count, then count brightness bytes
//         (0-255) for LD0-3, LD4 r,g,b, LD5 r,g,b. Brightness is the fraction
//         of simulated time the LED was on since the last status, so a
//         PWM-dimmed LED looks dim, as it does to your eye.
//     'F' frame:  u16 width, u16 height, u64 time in ps, width*height*3 RGB
//     'M' message: UTF-8 text for the log
//     'W' waveform finished: the path of the closed .vcd file
// stderr: everything else, including the design's $display output. (We move
// the real stdout aside at startup so $display can't corrupt the messages.)
//
// HDMI: the virtual monitor
// -------------------------
// We watch the serial TMDS pins exactly like a monitor's receiver does:
//   1. The clock pair sends one cycle per pixel. Its rising edge marks the
//      start of a 10-bit symbol on each data pair.
//   2. Between two rising edges, sample each data pair 10 times, in the
//      middle of each bit.
//   3. Decode each 10-bit symbol: either one of 4 control symbols (blanking,
//      carrying hsync/vsync on the blue pair), or a pixel byte.
//   4. Runs of pixels are lines; a vsync pulse ends the frame.
// So if your serializer, encoder or timing is wrong, the virtual monitor
// shows garbage or "no signal", just like a real one.
// =============================================================================

#include "Vboardsim_top.h"
#include "verilated.h"
#include "verilated_vcd_c.h"

#include <cerrno>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <fcntl.h>
#include <memory>
#include <string>
#include <sys/select.h>
#include <sys/stat.h>
#include <thread>
#include <unistd.h>
#include <vector>

// ---- messages to the IDE -----------------------------------------------------

static FILE* g_out = nullptr;   // the real stdout, binary messages only

static void put_u8(std::vector<uint8_t>& b, uint8_t v) { b.push_back(v); }
static void put_u16(std::vector<uint8_t>& b, uint16_t v) { for (int i = 0; i < 2; i++) b.push_back(v >> (8 * i)); }
static void put_u64(std::vector<uint8_t>& b, uint64_t v) { for (int i = 0; i < 8; i++) b.push_back(v >> (8 * i)); }

static void send(char type, const std::vector<uint8_t>& payload) {
    uint8_t head[5] = {(uint8_t)type};
    uint32_t n = payload.size();
    std::memcpy(head + 1, &n, 4);   // all our platforms are little-endian
    fwrite(head, 1, 5, g_out);
    fwrite(payload.data(), 1, n, g_out);
    fflush(g_out);
}

static void send_text(const std::string& s) {
    send('M', std::vector<uint8_t>(s.begin(), s.end()));
}

// ---- LEDs ----------------------------------------------------------------------

// Tracks how long each LED has been on since the last status message.
struct LedMeter {
    static const int N = 10;     // LD0-3, LD4 rgb, LD5 rgb
    bool     on[N] = {};
    uint64_t since[N] = {};      // time of the last change (or of the last report)
    uint64_t on_time[N] = {};

    void update(uint64_t t, const bool now[N]) {
        for (int i = 0; i < N; i++)
            if (now[i] != on[i]) {
                if (on[i]) on_time[i] += t - since[i];
                on[i] = now[i];
                since[i] = t;
            }
    }

    // Brightness 0-255 for each LED over [window_start, t], then restart.
    std::vector<uint8_t> report(uint64_t window_start, uint64_t t) {
        std::vector<uint8_t> out;
        uint64_t span = t - window_start;
        for (int i = 0; i < N; i++) {
            uint64_t lit = on_time[i] + (on[i] ? t - since[i] : 0);
            out.push_back(span ? (uint8_t)(255.0 * lit / span + 0.5) : (on[i] ? 255 : 0));
            on_time[i] = 0;
            since[i] = t;
        }
        return out;
    }
};

// ---- HDMI receiver -------------------------------------------------------------

struct TmdsSymbol {
    bool    control;   // true: a blanking control symbol, `ctrl` is valid
    uint8_t ctrl;      // the 2 control bits (on blue: bit0 = hsync, bit1 = vsync)
    uint8_t data;      // the pixel byte when control is false
};

// The inverse of tmds_encoder.v.
static TmdsSymbol tmds_decode(uint16_t s) {
    switch (s) {   // the 4 control symbols (DVI 1.0, section 3.3.3)
        case 0x354: return {true, 0, 0};
        case 0x0AB: return {true, 1, 0};
        case 0x154: return {true, 2, 0};
        case 0x2AB: return {true, 3, 0};
    }
    uint8_t d = (s & 0x200) ? ~s & 0xFF : s & 0xFF;   // bit 9: data was inverted
    uint8_t out = d & 1;
    for (int i = 1; i < 8; i++) {
        int bit = ((d >> i) ^ (d >> (i - 1))) & 1;     // bit 8: 1 = XOR, 0 = XNOR
        if (!(s & 0x100)) bit ^= 1;
        out |= bit << i;
    }
    return {false, 0, out};
}

struct HdmiReceiver {
    // One serial line: its value before the current symbol started, and the
    // changes since then.
    struct Line {
        bool value = false, start_value = false;
        std::vector<std::pair<uint64_t, bool>> changes;

        bool at(uint64_t t) const {           // the line's value at time t
            bool v = start_value;
            for (auto& c : changes) { if (c.first > t) break; v = c.second; }
            return v;
        }
        void next_symbol() { start_value = value; changes.clear(); }
    };

    Line     data[3];                // 0 = blue, 1 = green, 2 = red
    bool     clk = false;
    uint64_t last_rise = 0;
    bool     have_rise = false;

    // The picture being received
    bool     de = false, vsync = false, have_vsync = false;
    int      vsync_edges = 0;
    std::vector<uint8_t> frame;      // RGB, rows of `width` pixels
    std::vector<uint8_t> line;
    int      width = 0, height = 0;
    uint64_t frames_sent = 0;
    uint64_t last_symbol_time = 0;

    static const int MAX_W = 4096, MAX_H = 2400;

    // Call once per time step with the current pins.
    void sample(uint64_t t, bool clk_now, const bool d_now[3]) {
        if (clk_now && !clk) {               // rising edge: a symbol just ended
            if (have_rise) symbol(last_rise, t);
            last_rise = t;
            have_rise = true;
            for (auto& l : data) l.next_symbol();
        }
        clk = clk_now;
        for (int i = 0; i < 3; i++)
            if (d_now[i] != data[i].value) {
                data[i].value = d_now[i];
                data[i].changes.push_back({t, d_now[i]});
            }
    }

    void symbol(uint64_t t0, uint64_t t1) {
        uint16_t bits[3] = {};
        for (int ch = 0; ch < 3; ch++)
            for (int i = 0; i < 10; i++)     // sample in the middle of bit i
                if (data[ch].at(t0 + (t1 - t0) * (2 * i + 1) / 20)) bits[ch] |= 1 << i;
        TmdsSymbol b = tmds_decode(bits[0]), g = tmds_decode(bits[1]), r = tmds_decode(bits[2]);
        last_symbol_time = t1;

        if (b.control) {
            if (de) end_line();
            de = false;
            bool vs = b.ctrl & 2;
            if (have_vsync && vs != vsync) {
                // Each edge of the vsync pulse ends a frame (the second edge
                // ends an empty one, so either polarity works). The first
                // couple of edges after startup give partial frames, which a
                // real monitor doesn't show either.
                vsync_edges++;
                if (vsync_edges >= 3) end_frame(t1);
                else { frame.clear(); width = height = 0; }
            }
            vsync = vs;
            have_vsync = true;
        } else {
            de = true;
            if ((int)line.size() < MAX_W * 3) {
                line.push_back(r.control ? 0 : r.data);
                line.push_back(g.control ? 0 : g.data);
                line.push_back(b.data);
            }
        }
    }

    void end_line() {
        int w = line.size() / 3;
        if (w > 0 && height < MAX_H) {
            if (w > width) {                 // first (or a longer) line: widen the frame
                std::vector<uint8_t> wider(height * w * 3, 0);
                for (int y = 0; y < height; y++)
                    std::memcpy(&wider[y * w * 3], &frame[y * width * 3], width * 3);
                frame.swap(wider);
                width = w;
            }
            frame.resize((height + 1) * width * 3, 0);
            std::memcpy(&frame[height * width * 3], line.data(), line.size());
            height++;
        }
        line.clear();
    }

    void end_frame(uint64_t t) {
        if (height > 0 && width > 0) {
            std::vector<uint8_t> msg;
            put_u16(msg, width);
            put_u16(msg, height);
            put_u64(msg, t);
            msg.insert(msg.end(), frame.begin(), frame.end());
            send('F', msg);
            frames_sent++;
        }
        frame.clear();
        width = height = 0;
    }
};

// ---- main loop -----------------------------------------------------------------

static double wall_seconds() {
    using namespace std::chrono;
    return duration<double>(steady_clock::now().time_since_epoch()).count();
}

int main(int argc, char** argv) {
    // Keep the real stdout for messages, and point fd 1 at stderr so that
    // $display and Verilator's own prints go to the log instead.
    g_out = fdopen(dup(STDOUT_FILENO), "wb");
    dup2(STDERR_FILENO, STDOUT_FILENO);
    setvbuf(stdout, nullptr, _IOLBF, 0);
    fcntl(STDIN_FILENO, F_SETFL, fcntl(STDIN_FILENO, F_GETFL) | O_NONBLOCK);

    auto ctx = std::make_unique<VerilatedContext>();
    ctx->commandArgs(argc, argv);
    ctx->traceEverOn(true);
    auto top = std::make_unique<Vboardsim_top>(ctx.get(), "TOP");
    std::unique_ptr<VerilatedVcdC> vcd;
    std::string vcd_path;
    // Waveforms grow fast (a 125 MHz counter is ~6 MB per simulated ms) and
    // the IDE's viewer reads the whole file, so recordings stop at this size.
    const off_t VCD_LIMIT = 50 * 1000 * 1000;

    auto stop_trace = [&](const char* why) {
        if (!vcd) return;
        vcd->close();
        vcd.reset();
        send_text(std::string("waveform recording stopped") + why);
        send('W', std::vector<uint8_t>(vcd_path.begin(), vcd_path.end()));
    };

    bool     paused = false, realtime = true, idle_announced = false;
    LedMeter leds;
    HdmiReceiver hdmi;
    uint64_t window_start = 0;               // start of the current LED window (ps)
    double   wall_start = wall_seconds();    // wall time when sim time was `sim_anchor`
    uint64_t sim_anchor = 0;
    double   next_report = 0;
    std::string pending;                     // partial stdin line

    top->bs_btn = 0;
    top->bs_sw = 0;
    top->bs_hdmi_hpd = 1;

    auto set_bit = [](auto& port, int bit, bool on) {
        port = on ? (port | (1u << bit)) : (port & ~(1u << bit));
    };

    // Reads whatever the IDE sent. Returns false on "quit" or a closed stdin.
    auto read_commands = [&]() -> bool {
        char buf[512];
        for (;;) {
            ssize_t n = read(STDIN_FILENO, buf, sizeof buf);
            if (n == 0) return false;                       // IDE went away
            if (n < 0) return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR;
            pending.append(buf, n);
            size_t nl;
            while ((nl = pending.find('\n')) != std::string::npos) {
                std::string cmd = pending.substr(0, nl);
                pending.erase(0, nl + 1);
                char word[16] = {}, arg[400] = {};
                int a = 0, b = 0;
                if (sscanf(cmd.c_str(), "btn %d %d", &a, &b) == 2 && a >= 0 && a < 4) set_bit(top->bs_btn, a, b);
                else if (sscanf(cmd.c_str(), "sw %d %d", &a, &b) == 2 && a >= 0 && a < 2) set_bit(top->bs_sw, a, b);
                else if (sscanf(cmd.c_str(), "hpd %d", &a) == 1) top->bs_hdmi_hpd = a != 0;
                else if (cmd == "pause") paused = true;
                else if (cmd == "run") { paused = false; wall_start = wall_seconds(); sim_anchor = ctx->time(); }
                else if (sscanf(cmd.c_str(), "realtime %d", &a) == 1) {
                    realtime = a; wall_start = wall_seconds(); sim_anchor = ctx->time();
                }
                else if (cmd == "trace off") stop_trace("");
                else if (sscanf(cmd.c_str(), "%15s %399[^\n]", word, arg) == 2 && !strcmp(word, "trace")) {
                    if (!vcd) {
                        vcd = std::make_unique<VerilatedVcdC>();
                        top->trace(vcd.get(), 99);   // 99 = every level of the hierarchy
                        vcd->open(arg);
                        if (!vcd->isOpen()) { send_text(std::string("could not open ") + arg); vcd.reset(); }
                        else {
                            vcd_path = arg;
                            vcd->dump(ctx->time());
                            send_text(std::string("recording waveform to ") + arg);
                        }
                    }
                }
                else if (cmd == "quit") return false;
            }
        }
    };

    auto report = [&](uint64_t t) {
        std::vector<uint8_t> msg;
        put_u64(msg, t);
        auto b = leds.report(window_start, t);
        put_u8(msg, b.size());
        msg.insert(msg.end(), b.begin(), b.end());
        send('S', msg);
        window_start = t;
    };

    // Waits up to `seconds` for a command from the IDE (without busy-looping).
    auto wait_for_input = [](double seconds) {
        fd_set fds;
        FD_ZERO(&fds);
        FD_SET(STDIN_FILENO, &fds);
        timeval tv{0, (int)(seconds * 1e6)};
        select(STDIN_FILENO + 1, &fds, nullptr, nullptr, &tv);
    };

    // The 125 MHz board clock. We toggle it here rather than in Verilog:
    // a plain C++ assignment is several times faster than a Verilog
    // `always #4` loop. The wrapper tells us whether the design uses it.
    const uint64_t CLK_HALF_PS = 4000;
    top->bs_clk125 = 0;
    top->eval();                             // time 0: initial blocks run
    const bool has_clock = top->bs_has_clock;
    uint64_t next_clk_edge = CLK_HALF_PS;
    uint64_t steps = 0;
    while (!ctx->gotFinish()) {
        uint64_t t = ctx->time();

        // Look at the board's outputs after this time step.
        bool led_now[LedMeter::N];
        for (int i = 0; i < 4; i++) led_now[i] = (top->bs_led >> i) & 1;
        for (int i = 0; i < 6; i++) led_now[4 + i] = (top->bs_rgb >> i) & 1;
        leds.update(t, led_now);
        bool d[3] = {(bool)(top->bs_hdmi_d & 1), (bool)(top->bs_hdmi_d & 2), (bool)(top->bs_hdmi_d & 4)};
        hdmi.sample(t, top->bs_hdmi_clk, d);
        if (vcd) vcd->dump(t);

        // Every few thousand steps: commands, status, speed limit.
        if ((++steps & 0xFFF) == 0 || (!has_clock && !top->eventsPending())) {
            if (!read_commands()) break;
            double now = wall_seconds();
            if (now >= next_report) {
                report(t);
                next_report = now + 1.0 / 30;    // 30 updates a second
                struct stat st;
                if (vcd && stat(vcd_path.c_str(), &st) == 0 && st.st_size > VCD_LIMIT)
                    stop_trace(" at 50 MB (the limit)");
            }
            if (realtime) {                      // don't outrun the real board
                double ahead = (t - sim_anchor) * 1e-12 - (now - wall_start);
                if (ahead > 0.002) std::this_thread::sleep_for(std::chrono::duration<double>(ahead));
            }
            while (paused) {
                report(t);
                wait_for_input(0.1);
                if (!read_commands()) goto done;
            }
        }

        // The next thing to happen: our clock edge, or something the design
        // scheduled (a PLL output edge, a #delay).
        uint64_t next = next_clk_edge;
        if (top->eventsPending() && top->nextTimeSlot() < next) next = top->nextTimeSlot();
        if (has_clock) {
            ctx->time(next);
            if (next == next_clk_edge) {
                top->bs_clk125 = !top->bs_clk125;
                next_clk_edge += CLK_HALF_PS;
            }
        } else if (top->eventsPending()) {
            ctx->time(top->nextTimeSlot());
        } else {
            // Nothing scheduled: the design has no clock (pure logic, e.g.
            // led = btn). Wait for the IDE to change an input.
            if (!idle_announced) {
                send_text("the design has no clock running; it reacts to buttons and switches only");
                idle_announced = true;
            }
            // Simulated time then simply follows the wall clock.
            report(t);
            double before = wall_seconds();
            wait_for_input(0.05);
            if (!read_commands()) break;
            ctx->time(t + 1000 + (uint64_t)((wall_seconds() - before) * 1e12));
        }
        top->eval();
    }
done:
    report(ctx->time());
    stop_trace("");
    top->final();
    return 0;
}
