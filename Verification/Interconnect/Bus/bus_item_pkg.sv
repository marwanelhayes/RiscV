// Used by bus_interface and the bus_seq_pkg, bus_driver_pkg, bus_monitor_pkg, bus_scoreboard_pkg, bus_subscriber_pkg and bus_predictor_pkg packages.
package bus_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    localparam int DW       = FINAL_DATA_WIDTH;
    localparam int AW       = SOC_ADDR_WIDTH;
    localparam int DB       = DW / 8;
    localparam int MAX_SIZE = $clog2(DB);

    typedef enum {K_DRAM, K_ROM, K_FINISHER, K_CLINT, K_PLIC, K_UART,
                  K_GAP_FIN_CLINT, K_GAP_CLINT_PLIC, K_GAP_UART_TAIL,
                  K_HOLE_LOW, K_HOLE_ROM_IO, K_HOLE_MID, K_HOLE_HIGH, K_ALIAS} bus_kind_t;

    localparam bit ram_err_mode = 1'b1;


    typedef struct {
        bit [1:0]  dev;
        bit        write;
        logic      split;
        bit [25:0] off;
        bit [31:0] data;
        bit [3:0]  strb;
    } bus_apb_t;

    // Returns the lowest address of an address kind.
    function automatic bit [31:0] kind_lo (bus_kind_t k);
        // Selects the lowest address of the kind.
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

    // Returns the highest address of an address kind.
    function automatic bit [31:0] kind_hi (bus_kind_t k);
        // Selects the highest address of the kind.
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

    // Byte lanes of the bus a beat of 2**size bytes at addr occupies.
    function automatic bit [DB-1:0] lane_mask (bit [AW-1:0] addr, bit [CACHE_AXI_SIZE-1:0] size);
        int unsigned bytes;
        int unsigned lane0;
        bytes = 1 << size;
        lane0 = addr % DB;
        return DB'(((1 << bytes) - 1) << lane0);
    endfunction:lane_mask

    // Returns whether the bench device models raise PSLVERR for an APB offset.
    function automatic bit apb_slverr (bit [25:0] off);
        bit e;
        e = (off[4:2] == 3'b111);
        if (DW == 64)
            e = e || (off[5:2] == 4'b0100) || (off[5:3] == 3'b101);
        return e;
    endfunction:apb_slverr

    // Returns the base address of the map window selected by an index.
    function automatic bit [31:0] alias_base (bit [3:0] i);
        // Selects the window base by index.
        case (i)
            0:       return 32'h8000_0000;
            1:       return 32'h8400_0000;
            2:       return 32'h0000_1000;
            3:       return 32'h0000_2000;
            4:       return 32'h0010_0000;
            5:       return 32'h1000_1000;
            6:       return 32'h0200_0000;
            7:       return 32'h0201_0000;
            8:       return 32'h0C00_0000;
            default: return 32'h1000_0000;
        endcase
    endfunction:alias_base

    // Used by bus_item.
    class alias_cov;

        static alias_cov inst;

        bit [2:0] mode;
        bit [3:0] base;
        bit [4:0] flip;
        bit       write;

        covergroup cg;
            Mode_cg: coverpoint mode { bins explicit_range[] = {[0:3]}; bins computed = {[4:7]}; }
            Base_cg: coverpoint base iff (mode >= 4) { bins src[] = {[0:9]}; }
            Flip_cg: coverpoint flip iff (mode >= 4) { bins bit_[] = {[0:31]}; }
            Rw_cg: coverpoint write { bins rd = {0}; bins wr = {1}; }
            Base_x_Rw_cx: cross Base_cg, Rw_cg;
            Mode_x_Rw_cx: cross Mode_cg, Rw_cg;
        endgroup:cg

        // Constructs the alias_cov.
        function new ();
            cg = new();
        endfunction:new

        // Records the alias stimulus fields and samples the coverage group.
        static function void sample_item (bit [2:0] m, bit [3:0] b, bit [4:0] f, bit w);
            if (inst == null)
                inst = new();
            inst.mode = m;
            inst.base = b;
            inst.flip = f;
            inst.write = w;
            inst.cg.sample();
        endfunction:sample_item

    endclass:alias_cov

    // Used by bus_interface and the bus agent, sequence, scoreboard, subscriber and predictor classes.
    class bus_item extends uvm_sequence_item;

        `uvm_object_utils(bus_item)

        // Constructs the bus_item.
        function new (string name = "bus_item");
            super.new(name);
        endfunction: new

        rand bit                          rst;
        rand bus_kind_t                   kind;
        rand bit                          write;
        rand bit                          edge_near;
        rand bit [2:0]                    al_mode;
        rand bit [3:0]                    al_base;
        rand bit [4:0]                    al_bit;
        rand bit [11:0]                   al_off;
        rand bit [1:0]                    err_row;
        rand bit [AW-1:0]                 addr;
        rand bit [7:0]                    len;
        rand bit [CACHE_AXI_SIZE-1:0]     size;
        rand axi_burst_t                  burst;
        rand bit [DW-1:0]                 wdata [$];
        bit [DB-1:0]                      wstrb [$];
        rand int unsigned                 aw_delay;
        rand int unsigned                 w_delay;
        rand int unsigned                 w_gap;
        rand int unsigned                 b_delay;
        rand int unsigned                 rready_pct;
        rand bit                          bready_early;
        rand bit                          ovl;
        rand bus_item                     ovl_wr;
        bit                               inner;

        axi_resp_t                        resp [$];
        bit [DW-1:0]                      rdata [$];
        bus_apb_t                         apb [$];
        bit                               bready_seen;
        bit                               ovl_seen;

        constraint LowResetProb { rst dist {1'b1 := 199, 1'b0 := 1}; }

        constraint KindProb
        {
            kind dist {K_DRAM := 30, K_ROM := 14, K_FINISHER := 8, K_CLINT := 8, K_PLIC := 8, K_UART := 8,
                       K_GAP_FIN_CLINT := 3, K_GAP_CLINT_PLIC := 3, K_GAP_UART_TAIL := 3,
                       K_HOLE_LOW := 3, K_HOLE_ROM_IO := 3, K_HOLE_MID := 3, K_HOLE_HIGH := 3, K_ALIAS := 5};
        }

        constraint BreadyProb { bready_early dist {1'b1 := 1, 1'b0 := 3}; }

        constraint OvlProb { ovl dist {1'b1 := 1, 1'b0 := 19}; }

        constraint EdgeProb { edge_near dist {1'b1 := 1, 1'b0 := 3}; }

        constraint InKind
        {
            if (kind != K_ALIAS)
            {
                addr inside {[kind_lo(kind) : kind_hi(kind)]};
                edge_near -> addr inside {[kind_lo(kind) : kind_lo(kind) + 63], [kind_hi(kind) - 63 : kind_hi(kind)]};
            }
        }

        constraint AliasAddr
        {
            al_base inside {[0:9]};
            if (kind == K_ALIAS)
            {
                edge_near == 1'b0;
                (al_mode == 0) -> addr inside {[32'h1400_0000 : 32'h1400_0FFF]};
                (al_mode == 1) -> addr inside {[32'h8000_1000 : 32'h8000_1FFF]};
                (al_mode == 2) -> addr inside {[32'h8200_0000 : 32'h8200_FFFF]};
                (al_mode == 3) -> addr inside {[32'h0A00_0000 : 32'h0A00_FFFF]};
                (al_mode >= 4) -> addr == ((alias_base(al_base) ^ (32'h1 << al_bit)) + 32'(al_off));
            }
        }

        constraint ErrRowProb
        {
            err_row dist {2'd0 := 18, 2'd1 := 1, 2'd2 := 1};
            ((kind == K_DRAM) && ram_err_mode && err_row == 2'd1) -> addr[11:4] == 8'hEE;
            ((kind == K_DRAM) && ram_err_mode && err_row == 2'd2) -> addr[11:4] == 8'hDD;
        }

        constraint SizeLegal { size <= MAX_SIZE; }
        constraint Aligned   { (addr & ((1 << size) - 1)) == 0; }

        constraint BurstKind { burst dist {INCR := 7, FIXED := 3}; }

        constraint LenProb
        {
            if (kind inside {K_FINISHER, K_CLINT, K_PLIC, K_UART})
                len dist {0 := 80, [1:3] :/ 14, [16:31] :/ 3, 128 := 1, [129:255] :/ 3, 4 := 1, 8 := 1, 32 := 2, 64 := 2};
            else
                len dist {0 := 60, [1:3] :/ 20, [4:15] :/ 15, [16:63] :/ 5, [64:127] :/ 1, 128 := 1, [129:255] :/ 1};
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

        // Creates the paired overlap write item before randomization of an outer item.
        function void pre_randomize ();
            if (ovl_wr == null && !inner)
            begin
                ovl_wr = new("ovl_wr");
                ovl_wr.inner = 1'b1;
            end
        endfunction:pre_randomize

        // Returns the address of beat i of the burst.
        function bit [AW-1:0] beat_addr (int unsigned i);
            return (burst == FIXED) ? addr : addr + AW'(i << size);
        endfunction:beat_addr

        // Generates the write strobes of every beat, restricted to the active byte lanes and never zero.
        function void post_randomize ();
            bit [DB-1:0] mask;
            bit [DB-1:0] s;
            bit [DB-1:0] low_half;
            if (kind == K_ALIAS && rst)
                alias_cov::sample_item(al_mode, al_base, al_bit, write);
            low_half = DB'((1 << (DB / 2)) - 1);
            wstrb.delete();
            if (write)
            begin
                for (int i = 0; i <= len; i++)
                begin
                    mask = lane_mask(beat_addr(i), size);
                    // Selects one of four strobe patterns for the beat.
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

        // Clears the response, data and APB fields collected for the item.
        function void clear_outputs ();
            resp.delete();
            rdata.delete();
            apb.delete();
            wdata.delete();
            wstrb.delete();
            bready_seen = 1'b0;
            ovl_seen = 1'b0;
        endfunction:clear_outputs

        // Formats the item as a string for logging.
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

        // Returns true when the address lies in a window served by an APB bridge (finisher, CLINT, PLIC, UART).
        function bit bridge_addr (bit [31:0] a);
            return a[31:12] == 20'h00100 || a[31:16] == 16'h0200 || a[31:26] == 6'h03 || a[31:8] == 24'h100000;
        endfunction:bridge_addr

        // Compares one field and logs a mismatch.
        function bit chk(string name, logic [63:0] act, logic [63:0] exp);
            if (act !== exp)
            begin
                `uvm_info({name, " Mismatch"}, $sformatf("Expected: %0h Actual: %0h", exp, act), UVM_LOW)
                return 1'b0;
            end
            return 1'b1;
        endfunction:chk

        // Compares this actual item against the expected item field by field.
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
                    if (!write && (e.resp[i] == AXI_OKAY || bridge_addr(e.addr)) && i < rdata.size() && i < e.rdata.size())
                        ok &= chk($sformatf("rdata[%0d]", i), rdata[i], e.rdata[i]);
                end
                ok &= chk("apb transfers", apb.size(), e.apb.size());
                for (int i = 0; i < apb.size() && i < e.apb.size(); i++)
                begin
                    ok &= chk($sformatf("apb[%0d].dev", i), apb[i].dev, e.apb[i].dev);
                    ok &= chk($sformatf("apb[%0d].write", i), apb[i].write, e.apb[i].write);
                    ok &= chk($sformatf("apb[%0d].split", i), apb[i].split, e.apb[i].split);
                    ok &= chk($sformatf("apb[%0d].off", i), apb[i].off, e.apb[i].off);
                    ok &= chk($sformatf("apb[%0d].data", i), apb[i].data, e.apb[i].data);
                    ok &= chk($sformatf("apb[%0d].strb", i), apb[i].strb, e.apb[i].strb);
                end
            end
            return ok;
        endfunction:do_compare

        // Copies the stimulus and the collected outputs of an item.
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
            this.bready_seen = o.bready_seen;
            this.ovl_seen = o.ovl_seen;
        endfunction:do_copy

        // Copies the stimulus fields of an item.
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
            this.al_mode = o.al_mode;
            this.al_base = o.al_base;
            this.al_bit = o.al_bit;
            this.al_off = o.al_off;
            this.err_row = o.err_row;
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
            this.bready_early = o.bready_early;
            this.ovl = o.ovl;
            this.inner = o.inner;
            if (o.ovl_wr == null)
            begin
                this.ovl_wr = null;
            end
            else
            begin
                if (this.ovl_wr == null)
                    this.ovl_wr = new("ovl_wr");
                this.ovl_wr.copy_inputs(o.ovl_wr);
            end
        endfunction:copy_inputs

    endclass:bus_item

endpackage:bus_item_pkg
