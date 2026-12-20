// Clock loop for the Verilator model of riscv_soc (soc_vtop).
// Plusargs: +IMAGE (read by soc_vtop), +UART_LOG, +UART_RX, +UART_RX_AFTER, +UART_RX_GAP,
// +UART_DONE, +MAX_CYCLES, +TRACE_FROM, +TRACE_CYCLES, +SAVE_EVERY, +RESTORE.
// The UART_RX_AFTER and UART_DONE strings are matched against the last 256 TX bytes.
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <fstream>
#include <memory>
#include <sstream>
#include <string>

#include "Vsoc_vtop.h"
#include "verilated.h"
#include "verilated_save.h"
#if VM_TRACE
#include "verilated_fst_c.h"
#endif

struct Harness {
    uint64_t cycle = 0, rxpos = 0, armed = 0, next_rx = 0;
    std::string tail;
};

static std::string opt(int argc, char** argv, const char* name, const char* def) {
    const std::string p = std::string("+") + name + "=";
    for (int i = 1; i < argc; i++)
        if (strncmp(argv[i], p.c_str(), p.size()) == 0) return argv[i] + p.size();
    return def;
}

static bool ends_with(const std::string& s, const std::string& t) {
    return !t.empty() && s.size() >= t.size() && s.compare(s.size() - t.size(), t.size(), t) == 0;
}

static void save(Vsoc_vtop& top, const Harness& h, const std::string& name) {
    VerilatedSave os;
    os.open(name.c_str());
    const uint64_t v[4] = {h.cycle, h.rxpos, h.armed, h.next_rx};
    const uint64_t n = h.tail.size();
    os.write(v, sizeof v);
    os.write(&n, sizeof n);
    os.write(h.tail.data(), n);
    os << top;
    os.close();
}

static void restore(Vsoc_vtop& top, Harness& h, const std::string& name) {
    VerilatedRestore is;
    is.open(name.c_str());
    uint64_t v[4], n;
    is.read(v, sizeof v);
    is.read(&n, sizeof n);
    h.tail.resize(n);
    is.read(&h.tail[0], n);
    is >> top;
    is.close();
    h.cycle = v[0];
    h.rxpos = v[1];
    h.armed = v[2];
    h.next_rx = v[3];
}

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> ctx{new VerilatedContext};
    ctx->commandArgs(argc, argv);
    ctx->traceEverOn(true);
    const std::unique_ptr<Vsoc_vtop> top{new Vsoc_vtop{ctx.get()}};

    const std::string log_name = opt(argc, argv, "UART_LOG", "");
    const std::string rx_name = opt(argc, argv, "UART_RX", "");
    const std::string after = opt(argc, argv, "UART_RX_AFTER", "# ");
    const std::string done = opt(argc, argv, "UART_DONE", "");
    const std::string restore_name = opt(argc, argv, "RESTORE", "");
    const uint64_t gap = strtoull(opt(argc, argv, "UART_RX_GAP", "20000").c_str(), nullptr, 0);
    const uint64_t max_cycles = strtoull(opt(argc, argv, "MAX_CYCLES", "0").c_str(), nullptr, 0);
    const uint64_t save_every = strtoull(opt(argc, argv, "SAVE_EVERY", "0").c_str(), nullptr, 0);
    const uint64_t trace_from = strtoull(opt(argc, argv, "TRACE_FROM", "0").c_str(), nullptr, 0);
    const uint64_t trace_n = strtoull(opt(argc, argv, "TRACE_CYCLES", "0").c_str(), nullptr, 0);

    std::string rx;
    if (!rx_name.empty()) {
        std::ifstream f(rx_name, std::ios::binary);
        std::stringstream ss;
        ss << f.rdbuf();
        rx = ss.str();
    }
    FILE* log = log_name.empty() ? nullptr : fopen(log_name.c_str(), "w");

    Harness h;
    top->clk = 0;
    top->RxData = 0;
    top->RxSeq = 0;
    top->eval();
    if (!restore_name.empty()) {
        restore(*top, h, restore_name);
        ctx->time(2 * h.cycle);
        top->eval();
    }
    uint8_t last = top->TxSeq;
    std::deque<std::string> snaps;

#if VM_TRACE
    std::unique_ptr<VerilatedFstC> tfp;
#define DUMP() do { if (tfp) tfp->dump(ctx->time()); } while (0)
#else
#define DUMP() do {} while (0)
#endif

    const char* reason = nullptr;
    bool pass = false;
    while (!reason) {
#if VM_TRACE
        if (trace_n && h.cycle == trace_from) {
            tfp.reset(new VerilatedFstC);
            top->trace(tfp.get(), 99);
            tfp->open("trace.fst");
        }
        if (tfp && h.cycle == trace_from + trace_n) {
            tfp->close();
            tfp.reset();
        }
#endif
        if (h.armed && h.rxpos < rx.size() && h.cycle >= h.next_rx) {
            top->RxData = static_cast<uint8_t>(rx[h.rxpos++]);
            top->RxSeq = !top->RxSeq;
            h.next_rx = h.cycle + gap;
        }
        top->clk = 1;
        ctx->timeInc(1);
        top->eval();
        DUMP();
        top->clk = 0;
        ctx->timeInc(1);
        top->eval();
        DUMP();
        h.cycle++;

        if (top->TxSeq != last) {
            last = top->TxSeq;
            const char c = static_cast<char>(top->TxData);
            fputc(c, stdout);
            fflush(stdout);
            if (log) {
                fputc(c, log);
                fflush(log);
            }
            h.tail.push_back(c);
            if (h.tail.size() > 256) h.tail.erase(0, 1);
            if (!h.armed && !rx.empty() && ends_with(h.tail, after)) {
                h.armed = 1;
                h.next_rx = h.cycle + gap;
            }
            if (ends_with(h.tail, done)) {
                reason = "uart_done";
                pass = true;
            }
        }
        if (top->SimFinish) {
            reason = "finisher";
            pass = top->SimPass;
        } else if (max_cycles && h.cycle >= max_cycles) {
            reason = "max_cycles";
        }
        if ((h.cycle & 0xFFFFFF) == 0)
            fprintf(stderr, "[hb] cycle %llu minstret %llu pc %llx\n", (unsigned long long)h.cycle,
                    (unsigned long long)top->Minstret, (unsigned long long)top->Pc);
        if (save_every && h.cycle % save_every == 0) {
            snaps.push_back("snap_" + std::to_string(h.cycle) + ".bin");
            save(*top, h, snaps.back());
            if (snaps.size() > 2) {
                remove(snaps.front().c_str());
                snaps.pop_front();
            }
        }
    }
    printf("\nSOC RESULT %s reason=%s cycles=%llu minstret=%llu\n", pass ? "PASS" : "FAIL", reason,
           (unsigned long long)h.cycle, (unsigned long long)top->Minstret);
    fflush(stdout);
    if (log) fclose(log);
#if VM_TRACE
    if (tfp) tfp->close();
#endif
    top->final();
    return pass ? 0 : 1;
}
