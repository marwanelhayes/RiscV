// =============================================================================
// bus_item_pkg.sv
// -----------------------------------------------------------------------------
// Sequence item of the SoC bus environment: ONE AXI4 transaction (read or write,
// single beat or burst) issued the way the core does, one at a time.
//
// Stimulus is drawn per address kind (bus_kind_t): every mapped device, ROM,
// DRAM, the gaps between I/O devices inside the I/O window, and every hole
// outside it, each also near its window edges. Sizes, FIXED / INCR bursts,
// strobes and handshake delays are random within AXI4 legality (aligned start,
// no 4 KiB crossing, FIXED <= 16 beats, strobes only in the active byte lanes
// and never all zero).
//
// Outputs (filled by the monitor from the bus, by the predictor from the
// address map): one response per read beat, one for a write, the read data and
// the APB transfers seen on the device ports, in order.
// Compare masks: read data is compared only on OKAY beats (data on an error
// response is not defined by AXI4 A3.4.4); the transfer list is compared in full.
// =============================================================================
package bus_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    localparam int DW       = FINAL_DATA_WIDTH;
    localparam int AW       = SOC_ADDR_WIDTH;
    localparam int DB       = DW / 8;                // bytes per beat
    localparam int MAX_SIZE = $clog2(DB);            // widest AxSIZE (log2 bytes)

    typedef enum {K_DRAM, K_ROM, K_FINISHER, K_CLINT, K_PLIC, K_UART,
                  K_GAP_FIN_CLINT, K_GAP_CLINT_PLIC, K_GAP_UART_TAIL,
                  K_HOLE_LOW, K_HOLE_ROM_IO, K_HOLE_MID, K_HOLE_HIGH} bus_kind_t;

    // One APB transfer seen on a device port (data = PWDATA of a write, PRDATA of a read)
    typedef struct {
        bit [1:0]  dev;         // 0 finisher, 1 CLINT, 2 PLIC, 3 UART
        bit        write;
        bit [25:0] off;         // PADDR: offset inside the device
        bit [31:0] data;
        bit [3:0]  strb;        // PSTRB (zero on a read)
    } bus_apb_t;

    // Address range of each kind (Documentation/Notes/blocks/B7.md address map)
    function automatic bit [31:0] kind_lo (bus_kind_t k);
        case (k)
            K_DRAM:           return 32'h8000_0000;
            K_ROM:            return 32'h0000_1000;
            K_FINISHER:       return 32'h0010_0000;
            K_CLINT:          return 32'h0200_0000;
            K_PLIC:           return 32'h0C00_0000;
            K_UART:           return 32'h1000_0000;
            K_GAP_FIN_CLINT:  return 32'h0010_1000;
            K_GAP_CLINT_PLIC: return 32'h0201_0000;
            K_GAP_UART_TAIL:  return 32'h1000_0100;
            K_HOLE_LOW:       return 32'h0000_0000;
            K_HOLE_ROM_IO:    return 32'h0000_2000;
            K_HOLE_MID:       return 32'h1000_1000;
            default:          return 32'h8400_0000;
        endcase
    endfunction:kind_lo

    function automatic bit [31:0] kind_hi (bus_kind_t k);
        case (k)
            K_DRAM:           return 32'h83FF_FFFF;
            K_ROM:            return 32'h0000_1FFF;
            K_FINISHER:       return 32'h0010_0FFF;
            K_CLINT:          return 32'h0200_FFFF;
            K_PLIC:           return 32'h0FFF_FFFF;
            K_UART:           return 32'h1000_00FF;
            K_GAP_FIN_CLINT:  return 32'h01FF_FFFF;
            K_GAP_CLINT_PLIC: return 32'h0BFF_FFFF;
            K_GAP_UART_TAIL:  return 32'h1000_0FFF;
            K_HOLE_LOW:       return 32'h0000_0FFF;
            K_HOLE_ROM_IO:    return 32'h000F_FFFF;
            K_HOLE_MID:       return 32'h7FFF_FFFF;
            default:          return 32'hFFFF_FFFF;
        endcase
    endfunction:kind_hi

    // Byte lanes of the bus a beat of 2**size bytes at addr occupies
    function automatic bit [DB-1:0] lane_mask (bit [AW-1:0] addr, bit [CACHE_AXI_SIZE-1:0] size);
        int unsigned bytes;
        int unsigned lane0;
        bytes = 1 << size;
        lane0 = addr % DB;
        return DB'(((1 << bytes) - 1) << lane0);
    endfunction:lane_mask

    class bus_item extends uvm_sequence_item;

        `uvm_object_utils(bus_item)

        function new (string name = "bus_item");
            super.new(name);
        endfunction: new

        // ─── Stimulus ─────────────────────────────────────────────────────────
        rand bit                          rst;            // 0: pulse reset instead of a transaction
        rand bus_kind_t                   kind;
        rand bit                          write;
        rand bit                          edge_near;      // address within 64 B of a window edge
        rand bit [AW-1:0]                 addr;
        rand bit [7:0]                    len;            // AxLEN: beats - 1
        rand bit [CACHE_AXI_SIZE-1:0]     size;           // AxSIZE: log2 bytes
        rand axi_burst_t                  burst;
        rand bit [DW-1:0]                 wdata [$];
        bit [DB-1:0]                      wstrb [$];      // drawn in post_randomize from the lane mask
        rand int unsigned                 aw_delay;       // idle cycles before AW / AR
        rand int unsigned                 w_delay;        // idle cycles before the first W beat
        rand int unsigned                 w_gap;          // idle cycles between W beats
        rand int unsigned                 b_delay;        // cycles BVALID waits for BREADY
        rand int unsigned                 rready_pct;     // percent of cycles RREADY is high

        // ─── Outputs ──────────────────────────────────────────────────────────
        axi_resp_t                        resp [$];       // one per read beat, one for a write
        bit [DW-1:0]                      rdata [$];
        bus_apb_t                         apb [$];

        constraint LowResetProb { rst dist {1'b1 := 199, 1'b0 := 1}; }

        constraint KindProb
        {
            kind dist {K_DRAM := 30, K_ROM := 14, K_FINISHER := 8, K_CLINT := 8, K_PLIC := 8, K_UART := 8,
                       K_GAP_FIN_CLINT := 3, K_GAP_CLINT_PLIC := 3, K_GAP_UART_TAIL := 3,
                       K_HOLE_LOW := 3, K_HOLE_ROM_IO := 3, K_HOLE_MID := 3, K_HOLE_HIGH := 3};
        }

        constraint EdgeProb { edge_near dist {1'b1 := 1, 1'b0 := 3}; }

        constraint InKind
        {
            addr inside {[kind_lo(kind) : kind_hi(kind)]};
            edge_near -> addr inside {[kind_lo(kind) : kind_lo(kind) + 63], [kind_hi(kind) - 63 : kind_hi(kind)]};
        }

        constraint SizeLegal { size <= MAX_SIZE; }
        constraint Aligned   { (addr & ((1 << size) - 1)) == 0; }

        constraint BurstKind { burst dist {INCR := 7, FIXED := 3}; }

        // Devices mostly see single beats; bursts there exercise the SLVERR path
        constraint LenProb
        {
            if (kind inside {K_FINISHER, K_CLINT, K_PLIC, K_UART})
                len dist {0 := 85, [1:3] :/ 15};
            else
                len dist {0 := 60, [1:3] :/ 20, [4:15] :/ 15, [16:63] :/ 5};
            (burst == FIXED) -> len <= 15;
            (burst == INCR) -> ((addr % 4096) + ((len + 1) << size)) <= 4096;
        }

        constraint WriteData { wdata.size() == (write ? len + 1 : 0); }

        constraint Timing
        {
            aw_delay inside {[0:3]};
            w_delay inside {[0:3]};
            w_gap dist {0 := 70, [1:2] :/ 30};
            b_delay inside {[0:2]};
            rready_pct inside {25, 50, 100};
        }

        // Address of beat i (start address is aligned)
        function bit [AW-1:0] beat_addr (int unsigned i);
            return (burst == FIXED) ? addr : addr + AW'(i << size);
        endfunction:beat_addr

        // Strobes: only the active lanes, never zero (ponytail: all-zero strobes are not generated).
        // Modes: all active lanes, a random subset, lower half only, upper half only.
        function void post_randomize ();
            bit [DB-1:0] mask;
            bit [DB-1:0] s;
            bit [DB-1:0] low_half;
            low_half = DB'((1 << (DB / 2)) - 1);
            wstrb.delete();
            if (write)
            begin
                for (int i = 0; i <= len; i++)
                begin
                    mask = lane_mask(beat_addr(i), size);
                    case ($urandom_range(0, 3))
                        0: s = mask;
                        1: s = mask & DB'($urandom());
                        2: s = mask & low_half;
                        default: s = mask & ~low_half;
                    endcase
                    if (s == '0)
                        s = mask;
                    wstrb.push_back(s);
                end
            end
        endfunction:post_randomize

        function void clear_outputs ();
            resp.delete();
            rdata.delete();
            apb.delete();
            wdata.delete();
            wstrb.delete();
        endfunction:clear_outputs

        virtual function string convert2str();
            string s;
            s = $sformatf("rst=%0d kind=%s %s addr=%0h len=%0d size=%0d burst=%s", rst, kind.name(), write ? "WR" : "RD",
                          addr, len, size, burst.name());
            foreach (wdata[i])
                s = {s, $sformatf(" w%0d=%0h/%0h", i, wdata[i], wstrb[i])};
            foreach (resp[i])
                s = {s, $sformatf(" r%0d=%s", i, resp[i].name())};
            foreach (rdata[i])
                s = {s, $sformatf(" d%0d=%0h", i, rdata[i])};
            foreach (apb[i])
                s = {s, $sformatf(" apb%0d={dev=%0d %s off=%0h data=%0h strb=%0h}", i, apb[i].dev, apb[i].write ? "W" : "R",
                                  apb[i].off, apb[i].data, apb[i].strb)};
            return s;
        endfunction:convert2str

        function bit chk(string name, logic [63:0] act, logic [63:0] exp);
            if (act !== exp)
            begin
                `uvm_info({name, " Mismatch"}, $sformatf("Expected: %0h Actual: %0h", exp, act), UVM_LOW)
                return 1'b0;
            end
            return 1'b1;
        endfunction:chk

        // this = actual, rhs = expected
        virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
            bus_item e;
            bit ok;
            if (!$cast(e, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a bus_item")
                return 1'b0;
            end
            ok = super.do_compare(rhs, comparer);
            ok &= chk("rst", rst, e.rst);
            if (rst && e.rst)
            begin
                ok &= chk("resp beats", resp.size(), e.resp.size());
                for (int i = 0; i < resp.size() && i < e.resp.size(); i++)
                begin
                    ok &= chk($sformatf("resp[%0d]", i), resp[i], e.resp[i]);
                    // Read data only on an OKAY beat (AXI4 A3.4.4: data on an error is not defined)
                    if (!write && e.resp[i] == AXI_OKAY && i < rdata.size() && i < e.rdata.size())
                        ok &= chk($sformatf("rdata[%0d]", i), rdata[i], e.rdata[i]);
                end
                ok &= chk("apb transfers", apb.size(), e.apb.size());
                for (int i = 0; i < apb.size() && i < e.apb.size(); i++)
                begin
                    ok &= chk($sformatf("apb[%0d].dev", i), apb[i].dev, e.apb[i].dev);
                    ok &= chk($sformatf("apb[%0d].write", i), apb[i].write, e.apb[i].write);
                    ok &= chk($sformatf("apb[%0d].off", i), apb[i].off, e.apb[i].off);
                    ok &= chk($sformatf("apb[%0d].data", i), apb[i].data, e.apb[i].data);
                    ok &= chk($sformatf("apb[%0d].strb", i), apb[i].strb, e.apb[i].strb);
                end
            end
            return ok;
        endfunction:do_compare

        virtual function void do_copy(uvm_object rhs);
            bus_item o;
            super.do_copy(rhs);
            if (!$cast(o, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a bus_item")
                return;
            end
            copy_inputs(o);
            this.resp = o.resp;
            this.rdata = o.rdata;
            this.apb = o.apb;
        endfunction:do_copy

        virtual function void copy_inputs (uvm_object rhs);
            bus_item o;
            if (!$cast(o, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a bus_item")
                return;
            end
            this.rst = o.rst;
            this.kind = o.kind;
            this.write = o.write;
            this.edge_near = o.edge_near;
            this.addr = o.addr;
            this.len = o.len;
            this.size = o.size;
            this.burst = o.burst;
            this.wdata = o.wdata;
            this.wstrb = o.wstrb;
            this.aw_delay = o.aw_delay;
            this.w_delay = o.w_delay;
            this.w_gap = o.w_gap;
            this.b_delay = o.b_delay;
            this.rready_pct = o.rready_pct;
        endfunction:copy_inputs

    endclass:bus_item

endpackage:bus_item_pkg
